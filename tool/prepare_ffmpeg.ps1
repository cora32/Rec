$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$cache = Join-Path $root 'build\vendor'
$target = Join-Path $root 'tools\ffmpeg'
$archive = Join-Path $cache 'ffmpeg.zip'
$version = 'ffmpeg-9.1-essentials_build'
$sha256 = 'b9bbbb3acece000cbeec994f856649354e52c773807841e78908374b24d658fd'
New-Item -ItemType Directory -Force $cache, $target | Out-Null
if (!(Test-Path -LiteralPath $archive)) {
    Invoke-WebRequest "https://www.gyan.dev/ffmpeg/builds/packages/$version.zip" -OutFile $archive
}
if ((Get-FileHash -LiteralPath $archive).Hash -ne $sha256) {
    throw "FFmpeg archive checksum mismatch in $archive"
}
tar.exe -xf $archive -C $cache "$version/bin/ffmpeg.exe" "$version/LICENSE" "$version/README.txt"
if ($LASTEXITCODE -ne 0) { throw 'Cannot unpack FFmpeg' }
Copy-Item "$cache\$version\bin\ffmpeg.exe", "$cache\$version\LICENSE", "$cache\$version\README.txt" -Destination $target
