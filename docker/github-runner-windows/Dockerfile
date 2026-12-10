# Образ GitHub Actions self-hosted runner для Windows-контейнеров (Docker Desktop в режиме Windows containers).
# Сборка: docker build --build-arg RUNNER_VERSION=2.xxx.x --build-arg ARCH=x64 -t gh-runner-win docker/github-runner-windows
FROM mcr.microsoft.com/windows/servercore:ltsc2022
ARG RUNNER_VERSION
ARG ARCH=x64
SHELL ["powershell", "-NoProfile", "-Command", "$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue';"]
RUN [Net.ServicePointManager]::SecurityProtocol = 'Tls12'; \
    $a = (Invoke-RestMethod https://api.github.com/repos/git-for-windows/git/releases/latest).assets | Where-Object name -like 'MinGit-*-64-bit.zip' | Select-Object -First 1; \
    Invoke-WebRequest $a.browser_download_url -OutFile C:\mingit.zip; Expand-Archive C:\mingit.zip C:\git; Remove-Item C:\mingit.zip; \
    [Environment]::SetEnvironmentVariable('Path', $env:Path + ';C:\git\cmd', 'Machine')
WORKDIR C:\\actions-runner
RUN [Net.ServicePointManager]::SecurityProtocol = 'Tls12'; \
    Invoke-WebRequest "https://github.com/actions/runner/releases/download/v$env:RUNNER_VERSION/actions-runner-win-$env:ARCH-$env:RUNNER_VERSION.zip" -OutFile r.zip; \
    Expand-Archive r.zip .; Remove-Item r.zip
COPY entrypoint.ps1 C:/entrypoint.ps1
VOLUME C:\\data
ENTRYPOINT ["powershell", "-NoProfile", "-File", "C:\\entrypoint.ps1"]
