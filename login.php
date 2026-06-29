<?php
declare(strict_types=1);

$dbPath = __DIR__ . DIRECTORY_SEPARATOR . 'demo.db';
$logPath = __DIR__ . DIRECTORY_SEPARATOR . 'access.log';

function log_event(string $message): void
{
    global $logPath;

    $remoteAddress = $_SERVER['REMOTE_ADDR'] ?? 'unknown';
    $userAgent = $_SERVER['HTTP_USER_AGENT'] ?? 'unknown';
    $line = sprintf(
        "[%s] remote_addr=%s user_agent=%s %s%s",
        gmdate('Y-m-d\TH:i:s\Z'),
        $remoteAddress,
        json_encode($userAgent, JSON_UNESCAPED_SLASHES),
        $message,
        PHP_EOL
    );

    file_put_contents($logPath, $line, FILE_APPEND | LOCK_EX);
}

function redirect_to_form()
{
    header('Location: index.html', true, 302);
    exit;
}

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    redirect_to_form();
}

$username = $_POST['username'] ?? '';
$password = $_POST['password'] ?? '';

$db = new SQLite3($dbPath);
$db->exec(
    'CREATE TABLE IF NOT EXISTS users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        username TEXT NOT NULL UNIQUE,
        password TEXT NOT NULL,
        display_name TEXT NOT NULL
    )'
);

$seed = $db->prepare('INSERT OR IGNORE INTO users (username, password, display_name) VALUES (:username, :password, :display_name)');
$seed->bindValue(':username', 'admin', SQLITE3_TEXT);
$seed->bindValue(':password', 'Password123!', SQLITE3_TEXT);
$seed->bindValue(':display_name', 'Demo Administrator', SQLITE3_TEXT);
$seed->execute();

/*
 * Intentionally vulnerable for a local Elastic Security demo.
 * Do not copy this query pattern into any real application.
 */
$sql = "SELECT id, username, display_name FROM users WHERE username = '$username' AND password = '$password'";
log_event('event=login_attempt username=' . json_encode($username) . ' sql=' . json_encode($sql));

$result = $db->query($sql);
$user = $result ? $result->fetchArray(SQLITE3_ASSOC) : false;

if ($user) {
    log_event('event=login_success username=' . json_encode((string) $user['username']) . ' user_id=' . (int) $user['id']);
    $title = 'Login successful';
    $status = 'Authenticated as ' . htmlspecialchars((string) $user['display_name'], ENT_QUOTES, 'UTF-8');
    $detail = 'This page intentionally allowed unsafe SQL input for lab testing.';
} else {
    log_event('event=login_failure username=' . json_encode($username));
    $title = 'Login failed';
    $status = 'Invalid username or password.';
    $detail = 'Try the seeded demo account or a SQL injection test string in a lab environment.';
}
?>
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title><?php echo htmlspecialchars($title, ENT_QUOTES, 'UTF-8'); ?></title>
  <style>
    body {
      margin: 0;
      min-height: 100vh;
      display: grid;
      place-items: center;
      font-family: Arial, Helvetica, sans-serif;
      background: #f4f6f8;
      color: #17202a;
    }

    main {
      width: min(92vw, 440px);
      padding: 28px;
      border: 1px solid #d7dde3;
      border-radius: 8px;
      background: #ffffff;
      box-shadow: 0 12px 30px rgba(0, 0, 0, 0.08);
    }

    h1 {
      margin: 0 0 10px;
      font-size: 1.45rem;
    }

    p {
      margin: 0 0 16px;
      color: #52616f;
      line-height: 1.45;
    }

    a {
      color: #006bb4;
      font-weight: 700;
    }
  </style>
</head>
<body>
  <main>
    <h1><?php echo htmlspecialchars($status, ENT_QUOTES, 'UTF-8'); ?></h1>
    <p><?php echo htmlspecialchars($detail, ENT_QUOTES, 'UTF-8'); ?></p>
    <p><a href="index.html">Back to login</a></p>
  </main>
</body>
</html>
