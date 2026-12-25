FROM mcr.microsoft.com/windows/servercore:ltsc2022@sha256:bd297a590b34334c6985e02727de43f3bdb9b7e4b0eed94c847321424f7f849a
ARG ACT_VERSION=6.2.1
ARG ACT_SHA256=2a733d13c892166fc1e339d6f23ef68ba09bc47dddc65795d53e1ff96ffba15e
ARG ACT_SHA256_ARM64=f1d522b513e2e0e1864a2029b2c637b6b561ebf6bd8d22a02fc2d6f24873ba82
ARG ARCH=amd64
SHELL ["powershell", "-NoProfile", "-Command", "$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue';"]
RUN [Net.ServicePointManager]::SecurityProtocol = 'Tls12'; \
    New-Item -ItemType Directory C:\act | Out-Null; \
    Invoke-WebRequest "https://dl.gitea.com/act_runner/$env:ACT_VERSION/gitea-runner-$env:ACT_VERSION-windows-$env:ARCH.exe" -OutFile C:\act\act_runner.exe; \
    $want = if ($env:ARCH -eq 'arm64') { $env:ACT_SHA256_ARM64 } else { $env:ACT_SHA256 }; \
    $got = (Get-FileHash C:\act\act_runner.exe -Algorithm SHA256).Hash; if (-not $want -or $got -ne $want.ToUpperInvariant()) { throw "act_runner sha256 mismatch: $got" }; \
    $a = (Invoke-RestMethod https://api.github.com/repos/git-for-windows/git/releases/latest).assets | Where-Object name -like 'MinGit-*-64-bit.zip' | Select-Object -First 1; \
    Invoke-WebRequest $a.browser_download_url -OutFile C:\mingit.zip; Expand-Archive C:\mingit.zip C:\git; Remove-Item C:\mingit.zip; \
    [Environment]::SetEnvironmentVariable('Path', $env:Path + ';C:\git\cmd;C:\act', 'Machine')
COPY lang/ C:/lang/
COPY entrypoint.ps1 C:/entrypoint.ps1
VOLUME C:\\data
ENTRYPOINT ["powershell", "-NoProfile", "-File", "C:\\entrypoint.ps1"]
