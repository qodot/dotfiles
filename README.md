# dotfiles

## Rex

`rex/` 디렉토리에는 Rex 단축키 설정, 탭 및 세션 자동 제목 스크립트, 설치 스크립트가 들어 있습니다.

### 구성 파일

- `rex/init.lua`: 프로젝트별 세션 열기 액션과 단축키 설정
- `rex/auto-title.lua`: AI CLI 프롬프트 기준 탭 제목 및 작업 디렉토리 기준 세션 이름 자동 갱신 스크립트
- `rex/agy-usage.lua`: `agy usage --json`(Google Gemini)과 Z.ai Coding Plan API(GLM)를 60초마다 조회해 Rex 사이드바 전용 세션 라벨에 잔여 사용량 표시
- `rex/custom-notify.lua`: 에이전트 완료/대기/오류 시 `세션 이름 → 탭 이름 → 마지막 답변` 형식으로 macOS 알림 발송
- `rex/RexNotifier.swift`: Rex 아이콘을 적용하고 알림 클릭 시 해당 Rex 탭으로 이동하는 네이티브 macOS 알림 앱 (`~/Applications/RexNotifier.app`으로 자동 빌드, 최초 1회 시스템 설정 > 알림 > `RexNotifier` 허용 필요)
- `rex/install.sh`: `~/.config/rex/` 심볼릭 링크 연결, `RexNotifier.app` 빌드, macOS LaunchAgent(`com.qodot.rex-auto-title`, `com.qodot.rex-agy-usage`, `com.qodot.rex-custom-notify`) 등록, `rex config reload` 실행

### 다른 Mac에서 설치

```sh
git clone https://github.com/qodot/dotfiles.git ~/workspaces/qodot/dotfiles
~/workspaces/qodot/dotfiles/rex/install.sh
```

이미 클론된 환경에서 최신 설정을 반영할 때:

```sh
git -C ~/workspaces/qodot/dotfiles pull
~/workspaces/qodot/dotfiles/rex/install.sh
```

### 단축키

- `Ctrl+P`: 프로젝트 선택(`neoscan`, `indentm`, `backend`) 후 실행할 명령어(`Shell`, `g`, `p` 또는 직접 입력)를 고르는 2단계 다이얼로그
- `Cmd+Option+N` → `g` / `p` / `n` / `Enter`: `neoscan` 세션에 새 탭 열고 명령 실행 또는 빈 셸 열기
- `Cmd+Option+I` → `g` / `p` / `i` / `Enter`: `indentm` 세션에 새 탭 열고 명령 실행 또는 빈 셸 열기
- `Cmd+Option+B` → `g` / `p` / `b` / `Enter`: `backend` 세션에 새 탭 열고 명령 실행 또는 빈 셸 열기
- `Cmd+W` / `Cmd+Option+W`: 현재 팬 또는 탭을 닫기 전 확인 다이얼로그 표시

## Herdr

`herdr/` 디렉토리에는 Herdr 커스텀 모드, 단축키 설정, Antigravity 자동 탭 제목 훅, 설치 스크립트가 들어 있습니다.

### 구성 파일

- `herdr/mods/open-neoscan/`, `open-indentm/`, `open-backend/`: 프로젝트별 스페이스로 이동하거나 새 스페이스를 열어 새 탭을 실행하는 키 릴레이 모드
- `herdr/mods/project-picker/`: `Ctrl+P`로 프로젝트와 실행 명령어(`Shell`, `g`, `p` 또는 직접 입력)를 고르는 2단계 다이얼로그 모드
- `herdr/mods/confirm-close-tab/`, `confirm-close-pane/`: 탭 및 패인 닫기 전 확인 다이얼로그 모드
- `herdr/mods/usage-monitor/`: `agy`와 `zcode` 5시간 및 주간 잔여량을 사이드바 하단에 프로그레스 바로 표시하는 위젯 모드(60초 주기 갱신, 클릭 시 즉시 새로고침)
- `herdr/layouts/qodot.json`: 기본 `main` 레이아웃 사이드바 하단에 `usage-monitor`를 추가한 개인 레이아웃
- `herdr/keys.json`: Herdr 전역 단축키 설정
- `herdr/hooks/hooks.json`, `herdr/hooks/herdr-auto-title.sh`: 마지막 프롬프트(최대 40자)로 현재 Herdr 탭 이름을 갱신하는 Antigravity `PreInvocation` 훅
- `herdr/install.sh`: `~/.config/herdr-app/`(모드, 레이아웃, 키 설정) 및 `~/.gemini/config/` 심볼릭 링크 연결, `herdr-app check` 실행, `qodot` 레이아웃 전환

### 다른 Mac에서 설치

```sh
git clone https://github.com/qodot/dotfiles.git ~/workspaces/qodot/dotfiles
~/workspaces/qodot/dotfiles/herdr/install.sh
```

이미 클론된 환경에서 최신 설정을 반영할 때:

```sh
git -C ~/workspaces/qodot/dotfiles pull
~/workspaces/qodot/dotfiles/herdr/install.sh
```

### 단축키

- `Ctrl+P`: 프로젝트 선택(`neoscan`, `indentm`, `backend`) 후 실행할 명령어(`Shell`, `g`, `p` 또는 직접 입력)를 고르는 2단계 다이얼로그
- `Cmd+Option+N` → `g` / `p` / `n` / `Enter`: `neoscan` 스페이스에 새 탭을 열고 `agy`, `pi` 또는 빈 셸 실행
- `Cmd+Option+I` → `g` / `p` / `i` / `Enter`: `indentm` 스페이스에 새 탭을 열고 `agy`, `pi` 또는 빈 셸 실행
- `Cmd+Option+B` → `g` / `p` / `b` / `Enter`: `backend` 스페이스에 새 탭을 열고 `agy`, `pi` 또는 빈 셸 실행
- `Cmd+W`, `Cmd+Option+W`: 현재 탭 닫기 확인 다이얼로그
- `Cmd+Shift+W`: 현재 패인 닫기 확인 다이얼로그
