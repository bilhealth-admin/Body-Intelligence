param([ValidateSet('encrypt','decrypt')][string]$Mode)
$ErrorActionPreference = 'Stop'
[Console]::InputEncoding = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

# Local managed PostgreSQL test only. The synthesized fixture key travels on stdin.
$request = [Console]::In.ReadToEnd() | ConvertFrom-Json
[byte[]]$fixtureKey = [Convert]::FromBase64String($request.key)
if ($fixtureKey.Length -ne 32) { throw 'Invalid synthetic AES key length' }

$cipher = [Security.Cryptography.AesGcm]::new($fixtureKey, 16)
try {
    [byte[]]$data = [Convert]::FromBase64String($request.data)
    if ($Mode -eq 'encrypt') {
        [byte[]]$nonce = [Security.Cryptography.RandomNumberGenerator]::GetBytes(12)
        [byte[]]$encrypted = [byte[]]::new($data.Length)
        [byte[]]$tag = [byte[]]::new(16)
        $cipher.Encrypt($nonce, $data, $encrypted, $tag)
        @{
            nonce = [Convert]::ToBase64String($nonce)
            data = [Convert]::ToBase64String([byte[]]($encrypted + $tag))
        } | ConvertTo-Json -Compress
    } else {
        [byte[]]$nonce = [Convert]::FromBase64String($request.nonce)
        if ($nonce.Length -ne 12 -or $data.Length -le 16) {
            throw 'Invalid synthetic AES envelope'
        }
        [byte[]]$encrypted = $data[0..($data.Length - 17)]
        [byte[]]$tag = $data[($data.Length - 16)..($data.Length - 1)]
        [byte[]]$plain = [byte[]]::new($encrypted.Length)
        $cipher.Decrypt($nonce, $encrypted, $tag, $plain)
        [Convert]::ToBase64String($plain)
    }
} finally {
    $cipher.Dispose()
    [Array]::Clear($fixtureKey, 0, $fixtureKey.Length)
}
