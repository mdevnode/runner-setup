# Образ Gitea/Forgejo act_runner для Windows-контейнеров (официального нет).
# Сборка: docker build --build-arg ACT_VERSION=0.2.x --build-arg ARCH=amd64 -t gitea-runner-win docker/gitea-runner-windows
FROM mcr.microsoft.com/windows/servercore:ltsc2022
ARG ACT_VERSION
ARG ARCH=amd64
SHELL ["powershell", "-NoProfile", "-Command", "$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue';"]
RUN [Net.ServicePointManager]::SecurityProtocol = 'Tls12'; \
    New-Item -ItemType Directory C:\act | Out-Null; \
    Invoke-WebRequest "https://dl.gitea.com/act_runner/$env:ACT_VERSION/act_runner-$env:ACT_VERSION-windows-$env:ARCH.exe" -OutFile C:\act\act_runner.exe; \
    $a = (Invoke-RestMethod https://api.github.com/repos/git-for-windows/git/releases/latest).assets | Where-Object name -like 'MinGit-*-64-bit.zip' | Select-Object -First 1; \
    Invoke-WebRequest $a.browser_download_url -OutFile C:\mingit.zip; Expand-Archive C:\mingit.zip C:\git; Remove-Item C:\mingit.zip; \
    [Environment]::SetEnvironmentVariable('Path', $env:Path + ';C:\git\cmd;C:\act', 'Machine')
COPY entrypoint.ps1 C:/entrypoint.ps1
VOLUME C:\\data
ENTRYPOINT ["powershell", "-NoProfile", "-File", "C:\\entrypoint.ps1"]
