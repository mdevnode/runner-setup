# Образ GitLab Runner для Windows-контейнеров (executor shell/PowerShell внутри контейнера).
# Сборка: docker build --build-arg ARCH=amd64 -t gl-runner-win docker/gitlab-runner-windows
FROM mcr.microsoft.com/windows/servercore:ltsc2022
ARG ARCH=amd64
SHELL ["powershell", "-NoProfile", "-Command", "$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue';"]
RUN [Net.ServicePointManager]::SecurityProtocol = 'Tls12'; \
    New-Item -ItemType Directory C:\gitlab-runner | Out-Null; \
    Invoke-WebRequest "https://gitlab-runner-downloads.s3.amazonaws.com/latest/binaries/gitlab-runner-windows-$env:ARCH.exe" -OutFile C:\gitlab-runner\gitlab-runner.exe; \
    $a = (Invoke-RestMethod https://api.github.com/repos/git-for-windows/git/releases/latest).assets | Where-Object name -like 'MinGit-*-64-bit.zip' | Select-Object -First 1; \
    Invoke-WebRequest $a.browser_download_url -OutFile C:\mingit.zip; Expand-Archive C:\mingit.zip C:\git; Remove-Item C:\mingit.zip; \
    [Environment]::SetEnvironmentVariable('Path', $env:Path + ';C:\git\cmd;C:\gitlab-runner', 'Machine')
COPY entrypoint.ps1 C:/entrypoint.ps1
VOLUME C:\\data
ENTRYPOINT ["powershell", "-NoProfile", "-File", "C:\\entrypoint.ps1"]
