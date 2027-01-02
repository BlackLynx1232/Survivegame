# Survive (베타)

🌐 [🇬🇧 English](README.md) · [🇷🇺 Русский](README.ru.md) · [🇨🇳 中文](README.zh.md) · [🇯🇵 日本語](README.ja.md) · [🇫🇷 Français](README.fr.md) · [🇪🇸 Español](README.es.md) · [🇩🇪 Deutsch](README.de.md) · [🇮🇹 Italiano](README.it.md) · [🇵🇱 Polski](README.pl.md) · **🇰🇷 한국어** · [🇸🇦 العربية](README.ar.md)

> 영어 문서의 한국어 번역입니다. 명령어, 경로, 파일 이름은 원문 그대로 유지합니다.

<p align="center">
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-linux-x86_64.tar.gz" title="Linux용 다운로드"><img src="https://upload.wikimedia.org/wikipedia/commons/3/35/Tux.svg" alt="Linux" width="56" height="56"></a>
  &nbsp;&nbsp;&nbsp;&nbsp;
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-windows-x86_64.zip" title="Windows용 다운로드"><img src="https://upload.wikimedia.org/wikipedia/commons/8/87/Windows_logo_-_2021.svg" alt="Windows" width="56" height="56"></a>
</p>

<p align="center">
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-linux-x86_64.tar.gz"><img src="https://img.shields.io/badge/Linux%EC%9A%A9_%EB%8B%A4%EC%9A%B4%EB%A1%9C%EB%93%9C-x86__64-1f6f43?style=for-the-badge&logo=linux&logoColor=white" alt="Linux용 다운로드"></a>
  &nbsp;
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-windows-x86_64.zip"><img src="https://img.shields.io/badge/Windows%EC%9A%A9_%EB%8B%A4%EC%9A%B4%EB%A1%9C%EB%93%9C-x86__64-0078d6?style=for-the-badge&logo=data%3Aimage%2Fsvg%2Bxml%3Bbase64%2CPHN2ZyBmaWxsPSIjZmZmZmZmIiByb2xlPSJpbWciIHZpZXdCb3g9IjAgMCAyNCAyNCIgeG1sbnM9Imh0dHA6Ly93d3cudzMub3JnLzIwMDAvc3ZnIj48dGl0bGU%2BV2luZG93cyAxMTwvdGl0bGU%2BPHBhdGggZD0iTTAsMEgxMS4zNzdWMTEuMzcySDBaTTEyLjYyMywwSDI0VjExLjM3MkgxMi42MjNaTTAsMTIuNjIzSDExLjM3N1YyNEgwWm0xMi42MjMsMEgyNFYyNEgxMi42MjMiLz48L3N2Zz4%3D&logoColor=white" alt="Windows용 다운로드"></a>
</p>

> [!NOTE]
> **지원 플랫폼: <img src="https://upload.wikimedia.org/wikipedia/commons/3/35/Tux.svg" alt="Linux" width="20" height="20"> 및 <img src="https://upload.wikimedia.org/wikipedia/commons/8/87/Windows_logo_-_2021.svg" alt="Windows" width="20" height="20">.** 포터블 패키지에는 미리 빌드된 Rust 엔진이 포함되어 있습니다(Windows 빌드에는 포터블 Ruby 3.3 런타임도 함께 들어 있습니다). 위 버튼을 눌러 해당 시스템용 압축 파일을 내려받으세요.

## 목차

- [빠른 시작](#빠른-시작)
- [휴대용 패키지](#휴대용-패키지)
- [조작](#조작)
- [게임플레이](#게임플레이)
- [저장 및 지속성](#저장-및-지속성)
- [렌더링과 성능](#렌더링과-성능)
- [설정과 현지화](#설정과-현지화)
- [플랫폼 지원](#플랫폼-지원)
- [개발](#개발)
- [환경 변수](#환경-변수)

## 빠른 시작

**요구 사항**

- **CRuby 3.3**(MRI). JRuby나 Java는 필요 없습니다.
- **Rust 엔진**: Linux x86_64용은 `vendor/linux-x86_64/survive_engine.so`에 포함되어 있거나 직접 빌드.
- **Python 3**(선택): 백그라운드에서 몬스터 내비게이션 모델 학습.
- **Vulkan**(선택): GPU 월드 렌더링.
- **GTK3 + Cairo**(Linux/BSD): 네이티브 Cairo 렌더링 경로.

**실행**

```sh
bash bin/run          # Linux / macOS
bin\run.bat           # Windows
```

런처는 CRuby를 찾고 `rust_engine/target/release/` 또는 `vendor/<os>-<arch>/`의 엔진을 사용하며, 누락된 gem을 Bundler로 설치합니다. 라이브러리 이름: `survive_engine.so`, `survive_engine.dylib`/`.bundle`, `survive_engine.dll`.

**엔진 빌드**

```sh
bash bin/build-rust-engine        # Linux / macOS
bin\build-rust-engine.bat         # Windows
```

Rust(`cargo`), C 컴파일러/링커(Ubuntu/Debian `build-essential`, macOS Xcode CLI tools, Windows Visual Studio C++ tools), CRuby 개발 헤더, `libclang`(`LIBCLANG_PATH` 지정 가능)이 필요합니다. 스크립트는 CRuby를 명시적으로 선택하고, `cc`가 없으면 다른 링커로 대체하며, 소스 경로를 `/build`로 리매핑해 바이너리에 개인 경로가 남지 않게 하고, 컴파일러가 없으면 설치 안내를 출력합니다.

**Ruby gem 수동 설치**

```sh
bundle install
PATH="/usr/bin:/bin:$PATH" BUNDLE_PATH="$HOME/.local/share/gem/bundle/cruby/3.3.0" \
  /usr/bin/bundle3.3 install
```

## 휴대용 패키지

```sh
bash bin/package-release           # Linux / macOS
bin\package-release.bat            # Windows
```

결과:

- `dist/SurviveGame-<os>-<arch>/` — 바로 복사할 수 있는 폴더
- `dist/SurviveGame-<os>-<arch>.tar.gz` 및 `.zip`(Linux/macOS)
- `dist/SurviveGame-windows-<arch>/` 및 `.zip`(Windows)
- **데스크톱 앱**: `SurviveGame`(Linux), `SurviveGame.exe`(Windows), `SurviveGame.app`(macOS 번들: `Info.plist`, `AppIcon.icns`, `Contents/MacOS/SurviveGame`).
- **벤더 엔진**: `vendor/<os>-<arch>/`에 Linux·Windows·macOS용 사전 빌드 엔진이 있습니다. `bin/build-vendor`(Windows는 `bin\build-vendor.bat`)로 현재 OS 엔진을 갱신하며, CI `.github/workflows/vendor.yml`이 모든 플랫폼의 엔진과 앱을 빌드합니다.
- **Linux에서 Windows 빌드**: `bash bin/package-release-windows`가 `dist/SurviveGame-windows-x86_64/`를 크로스 빌드하고(사전 빌드된 `vendor/windows-x86_64/survive_engine.dll`, `SurviveGame.exe`, 포터블 Windows Ruby 3.3, Windows gem), `bash bin/run-wine`으로 Wine을 통해 실행합니다. `bash bin/build-rust-engine-windows`는 Linux에서 MinGW-w64(UCRT)로 `vendor/windows-x86_64/survive_engine.dll`을 다시 빌드합니다.

패키지에는 앱(`lib`, `assets`, `locales`, `bin`, 테스트, README, Gemfile), Rust 소스, 플랫폼용 사전 빌드 엔진(`vendor/<os>-<arch>/`), Ruby gem 번들(`vendor/gems/`)이 포함됩니다. `.idea`, `.dsh`, `.vscode`, `.gigacode`, `.run` 폴더와 `rust_engine/target`은 제외되며, 스크립트는 네이티브 확장을 정리하고 개발자 홈 디렉터리 경로가 남아 있으면 실패합니다. 압축을 풀고 `bash bin/run`(또는 `bin\run.bat`)을 실행하세요.

패키지는 플랫폼별로 빌드해야 합니다(엔진과 네이티브 gem은 대상 OS/아키텍처와 Ruby ABI). Linux/macOS는 `bash bin/package-release`, Windows는 `bin\package-release.bat`가 `vendor\windows-<arch>\survive_engine.dll`과 Windows gem을 모아 PowerShell로 ZIP을 만듭니다.

## 조작

| 동작 | 키 |
| --- | --- |
| 이동(대각선 포함) | `WASD` 또는 방향키 |
| 달리기 | `Alt` 누르기 |
| 채집 / 공격 / 사용 | 근처 오브젝트나 몬스터 좌클릭 |
| 설치 / 점화 / 요리 / 탑승 / 먹기 | 우클릭(플레이어 위에서 길게 누르면 먹기) |
| 인벤토리 열기 | `E` |
| 핫바 선택 | 클릭 또는 `1`–`9` |
| 선택한 음식 먹기 | `F` |
| 가장 가까운 덤불 채집 / 돌 채굴 | `I` |
| 가진 재료로 도끼 제작 | `C` |
| FPS 카운터(왼쪽 위) | 항상 표시 |
| 카메라 줌(최대 시야 2배) | `Z` 또는 마우스 휠 |
| 일시정지 / 조작 설정 / 월드 목록 | `Escape` |

일시정지 메뉴에서 키를 재지정할 수 있습니다(동작 선택 후 라틴 문자나 숫자 입력, `Escape` 취소). 이미 쓰인 키는 서로 바뀝니다. 방향키는 항상 이동에 사용할 수 있습니다. 파일: `$XDG_CONFIG_HOME/survive/controls.json`(또는 `~/.config/survive/controls.json`).

## 게임플레이

### 월드와 모드

- **월드 생성**: 계절, 월, 시간대, 하루/계절 길이, 월드 유형, 자원·동물·적 밀도, 게임 모드, 난이도, 시작 구조물(꺼진 모닥불), 보너스 상자, 사망 시 인벤토리 유지, 월드 이름.
- **모드**: 생존, 크리에이티브, 모험. 크리에이티브는 체력/배고픔이 항상 가득 차고 굶주림·익사·기온 피해가 없으며 상태 바가 숨겨집니다(무한 인벤토리는 아직 없음). 모험은 채집과 사냥이 불가능하지만 자기방어는 가능합니다.
- **시드와 생성**: 시드로 지형과 자원이 정해지며 같은 시드라도 월드 ID는 다릅니다. Rust가 8×8 청크를 병렬 생성하고 5×5 활성 범위(최대 256개 청크 캐시)를 유지합니다. 좌표 제한 ±1,000,000,000. 게임 맵은 아직 생성 PNG 미리보기와 일치하지 않습니다.
- **월드 목록**: SQLite `$XDG_DATA_HOME/survive/worlds.sqlite3`(또는 `~/.local/share/survive/worlds.sqlite3`). 월드를 삭제하면 상태, 서브청크, 미리보기를 지우고 DB를 압축합니다.

### 채집, 동물, 음식

- 덤불은 1클릭에 베리, 나무는 5클릭에 목재와 사과, 돌은 5클릭(곡괭이 있으면 2클릭)에 돌을 줍니다. 진행도는 저장됩니다.
- 철광석은 돌 2개와 철 1개를 주며 철 곡괭이는 한 번에 캡니다. 도끼/곡괭이는 동물 피해도 높입니다.
- 평화로운 동물은 1초에 한 번 움직이고 풀을 뜯으며 공격받으면 도망칩니다. 3클릭으로 생고기, 가위로 양털. 생고기는 배고픔 8, 구운 고기는 25를 회복합니다.
- 먹으면 회복한 배고픔에 비례해 체력도 회복됩니다. 배고픔 ≥ 50이고 체온이 안전하면 체력이 천천히 재생됩니다.
- 성공한 행동 40회마다 배고픔이 1 감소하며(이동 포함), 배고픔이 바닥나면 체력이 줄어듭니다.

### 인벤토리와 제작

`E`로 세 패널이 열립니다: 레시피 책, 3×3 제작 + 인벤토리, 캐릭터 패널(스프라이트, 보조 손 「ВТОРАЯ РУКА」, 네 개의 방어구 슬롯 「БРОНЯ」: 투구, 흉갑, 바지, 부츠).

- 좌클릭: 집기/놓기/합치기/교환; 우클릭: 스택 절반 또는 하나 놓기; 왼쪽 버튼 누른 채 드래그.
- 우클릭을 누른 채 이동하면 지나가는 슬롯에 하나씩 놓습니다.
- 제작 결과도 일반 스택처럼 커서로 옮길 수 있습니다(빈 커서 필요). 레시피는 이동·좌우 반전 가능.
- 유니크 아이템(도구, 라이터, 가위, 방어구 각 부위)은 하나만 소유; 각 방어구 슬롯에는 해당 부위만 들어갑니다.
- 인벤토리, 보조 손, 제작 칸, 선택, 커서가 저장되며 구버전 레이아웃은 자동 이전됩니다(옛 `wool_armor` → 흉갑).

기본 레시피(3×3, 표시된 칸마다 아이템 1개 소모):

```text
Stone axe (1 axe)      Stone pickaxe (1 pickaxe)    Iron versions
stone stone .          stone stone stone            replace stone with iron
wood  wood  .          .     wood  .                 in the same pattern
.     wood  .          .     wood  .
```

```text
Planks (4)      Campfire (1)          Lighter (1)    Oar (1)          Boat (1)
wood  .  .      stone . stone         stone  .  .    .  planks .      oar    .  .
.     .  .      .     .     .         planks .  .    .  planks .      planks .  planks
.     .  .      planks planks planks  .      .  .    .  .      .      planks planks planks
```

아직 별도 작업대는 없습니다. 배를 제작하면 노를 소모하므로 조종용으로 하나 더 만드세요.

석탄 광석은 철광석과 비슷하며 곡괭이로 캐면 석탄과 돌이 나옵니다. 석탄과 판자 1개로 제작 칸에서 횃불 4개를 만들 수 있습니다.

### 가위, 양털, 방어구

```text
Iron shears (1, 2 iron ingots):
. . iron
. iron .
. . .
```

핫바에서 가위를 선택하고 인접한 양을 좌클릭하면 양털 1–3개를 얻고, 동물은 놀라지만 죽지 않으며 털 깎임 상태가 되어 민양 스프라이트(분홍 피부, 얇은 몸, 양털 없음)로 바뀝니다. 1분(60틱) 후 양털이 다시 자라며 타이머는 동물과 청크 캐시에 저장됩니다.

양털 방어구는 4부위 세트(마인크래프트 스타일):

| 부위 | 비용 | 모양 |
| --- | --- | --- |
| 투구 | 양털 5 | `XXX / X.X` |
| 흉갑 | 양털 8 | `X.X / XXX / XXX` |
| 바지 | 양털 7 | `XXX / X.X / X.X` |
| 부츠 | 양털 4 | `X.X / X.X` |

풀 세트는 양털 24개. 각 부위는 유니크이며 해당 슬롯에만 들어가고 저장됩니다.

### 모닥불, 보트, 여행

- 빈 인접 칸에 우클릭으로 모닥불을 설치합니다. 라이터로 점화, 생고기로 요리 시작 후 5초 뒤 우클릭으로 구운 고기를 회수합니다. 요리는 플레이어 근처 활성 청크에서만 진행됩니다.
- 탐험은 강, 호수, 바다를 결정적으로 생성합니다. 강은 걸어서 건널 수 있고, 호수/바다에서는 배 없이 초당 체력 5가 줄어듭니다. 일시정지하면 피해가 멈춥니다.
- 인접 물에 우클릭으로 보트를 설치, 보트 우클릭으로 탑승, 이동 키로 젓기, 플레이어 우클릭으로 빈 인접 해안에 하선. 얼어붙은 물은 익사를 막고 이동을 80% 늦추지만 보트는 정상 작동합니다.
- 핫바(또는 보조 손)에 횃불을 선택하면 플레이어 손에서 불이 붙습니다. 모닥불보다 작은 반경으로 길을 밝히고, 아주 약하게 몸을 데우며(모닥불보다 훨씬 약함), 적대 몹을 멀리합니다. 라이터로 타고 있는 모닥불을 끌 수 있습니다.
- 천막은 양털을 삼각형 모양(윗줄 3개, 가운데 1개, 아래 1개)으로 제작하며, 우클릭으로 인접한 빈 칸에 설치하고 좌클릭으로 회수합니다. 천막을 우클릭하면 플레이어가 안으로 들어가 잠이 들고, 화면이 완전히 검게 변하며(검은 화면 위에 상단 시계와 상태 표시만 유지) 시계 바늘이 정확히 8게임 시간 동안 빠르게 돌고 깨어납니다(잠자리는 20:00 이후에만 가능). 천막에 들어가는 순간의 체온이 저장되어 수면 중에도 그대로 유지됩니다. 수면 중에는 새 몹이 생성되지 않고, 기존 동물과 적대 몹은 C 수면 정책으로 원래 갔을 위치로 순간이동합니다(한 번의 C 시뮬레이션으로 FPS 저하 없음). 적대 몹은 아침에 기존 규칙대로 사라집니다.

### 몬스터와 내비게이션

- 좀비, 스켈레톤, 거미, 뱀파이어가 밤에 나타나 추격하고 근접 공격합니다. 뱀파이어가 가장 강하고 좀비/스켈레톤이 약합니다. 난이도가 피해를 바꾸며 평화 난이도는 적 생성을 막습니다. 새벽이나 멀어지면 사라집니다.
- 생성은 활성 청크의 완전히 보이는 빈 육지 칸에서 플레이어와 최소 3칸 거리에서만 일어납니다. 동물은 최대 10초마다 1마리(한도 8/12/16), 적은 한도 4/6/8, 간격 8/5/3초.
- 몬스터 판단은 작은 C11 모듈(국소 회피, 전역 경로 탐색 없음)이 하며 Rust가 검증·적용합니다. 모든 몬스터에 방향별 2D 스프라이트(걷기, 공격, 피격, 사망).
- 백그라운드 Python 3가 공용 내비게이션 모델을 학습합니다(5×5 지도, Dijkstra 라벨, 평균 퍼셉트론). 가중치는 `$XDG_CACHE_HOME/survive/navigation`(또는 `~/.cache/survive/navigation`)에 배타적 잠금, 원자적 교체, 학습 스크립트와 `mob_learning.py`의 SHA-256과 함께 캐시됩니다. Rust가 9×9 시야를 주고 C가 도달 가능한 칸을 탐색하며 랭커가 동일 비용 경로를 고릅니다. 모델이 없거나 오류면 기존 정책을 사용합니다. 자세한 내용은 `rust_engine/native/NAVIGATION.md`. 두 번째 Python 스크립트가 적대 몹용 불 회피 모델(모닥불과 플레이어 횃불의 빛에서 벗어나기)을 학습합니다: `rust_engine/native/train_fire_avoidance.py`가 가중치를 `$XDG_CACHE_HOME/survive/fire_avoidance`에 캐시하고, C 정책이 학습된 가중치를 적용해 히스테리시스로 선택을 완만하게 만들어 몹이 빛 밖으로 안정적으로 벗어납니다.
- 적대 몹은 불을 무서워합니다. 켜진 모닥불과 횃불을 든 플레이어에게서 도망치며 불로 밝혀진 구역에 들어오지 않습니다. 동물도 켜진 모닥불을 피합니다. 몹의 왼쪽 프레임은 정확한 좌우 반전이라 어느 방향에서도 거꾸로 서지 않습니다.

### 계절, 날씨, 기온

- **시계**: 게임 하루 4분, 기본 계절 30일(3개월). 시간대 길이는 계절에 따라 부드럽게 변하는 가중치(봄 아침, 여름 낮, 가을 저녁, 겨울 밤). 시계, 달력, 연도(1월 1일 증가)가 저장됩니다. 일시정지하면 월드가 멈추고, 인벤토리를 열어도 동물과 요리는 계속됩니다.
- **단풍과 강수**: 나무마다 고정된 가을 색(노랑, 주황, 빨강)이 있습니다. 9월 초에는 아직 녹색이고, 10월을 향해 노랗고 붉게 물들며 10월 동안 서서히 잎이 떨어집니다. 4월에는 잎이 똑같이 서서히 돌아와 5월에 완전해집니다. 겨울은 보로네시형 온화한 기후(추운 눈 많은 겨울, 비 오는 꽃 피는 봄, 바람 많고 건조한 가을) 그대로이지만, 여름은 사우디아라비아처럼 극단적으로 뜨겁고 건조해집니다: 6–8월에는 비가 전혀 오지 않고 작열하는 햇볕만 내리쬡니다(+40…+50 °C). 날씨는 시드와 날짜로 결정됩니다.
- **수관의 눈과 떨어진 잎**: 눈이 내리면 나무와 덤불의 수관에도 눈이 쌓이고(기온이 영상이면 녹으며 따뜻할수록 빠르고 +10 °C 이상에서는 즉시 사라집니다). 낙엽은 화면이 아니라 월드의 나무에 붙어 있습니다. 땅에 떨어진 잎은 4일 동안 남고, 이후 4일 동안 시들어 갈색이 된 뒤 사라집니다.
- **눈**: 눈은 강설 시(기온이 영하일 때)에만 나타나며 조금씩 차곡차곡 쌓입니다. 강설이 없으면 땅에는 눈이 없습니다(11–4월 눈의 계절에 시작한 월드는 처음부터 눈이 덮여 있습니다). 기온이 영상이면 녹고 따뜻할수록 더 빠르며(비가 오면 더욱 빨라짐), +10 °C 이상에서는 즉시 사라집니다. 5월에는 사라집니다. 눈은 별도 기하학 모델 레이어(연한 파란 타일, 그림자 있는 눈더미, 플레이어·동물·적의 발자국)로 그려지며, 발자국은 시간이 지나면 흐려지고 눈이 녹으면 사라집니다.
- **기온**: 겨울에는 1월 중순에 -20 °C까지 빠르게 떨어집니다(12월 1일과 2월 말은 -5 °C 부근). 5월과 9월은 고전적인 기온(5월 마지막 날과 9월 1일 +22 °C) 그대로입니다. 6월 1일에는 이미 +25 °C이며, 완만하지만 빠르게 7월 초 +45 °C까지 오르고 7월 중순 +50 °C에 이르며, 8월 10일에 +25 °C, 9월 1일에 +22 °C로 돌아옵니다. 과열은 이제 +25 °C부터 시작됩니다(이전 +35 °C): 0 °C 미만 또는 +25 °C 이상이 15초 지속되면 5초마다 피해 2; 크리에이티브는 면역.
- **양털 방어구**: 각 부위가 항상 보온을 더합니다(투구 +5 °C, 흉갑 +10 °C, 바지 +7 °C, 부츠 +3 °C). 풀 세트는 +25 °C와 쾌적 하한 +5 °C를 주며 가열 속도가 세트에 비례해 증가합니다. 보너스는 모든 기온에서 적용되므로 영하가 아닌 날씨에는 +25 °C를 넘겨 과열 피해를 줄 수 있고, 벗으면 체온이 내려갑니다. 대피소는 미구현.
- **입자**: 비는 길이·속도·불투명도가 다양한 다층 대각선 빗줄기, 눈은 크기가 다른 층상 눈송이에 흔들림과 가까운 눈송이의 밝은 핵. 밀도는 창 크기와 「Частицы」 설정에 따라 조절되며 몇 번의 Cairo 경로 채우기로 일괄 그립니다.
- **태양 그림자**: 동쪽에서 떠서 남쪽을 지나 서쪽으로 지며, 여름에는 높고(7월 ≈60°) 겨울에는 낮습니다(1월 ≈30°). 지평선 근처에서 사라지고 서로 겹치지 않으며 밤에는 없습니다. 그림자는 대상의 실루엣을 그대로 따라갑니다. 몹은 몹 모양의 그림자를, 나무는 잎과 줄기 모양의 그림자를 드리웁니다.
- **밤과 모닥불 불빛**: 아침과 저녁은 박명이고 밤이 가장 어둡습니다. 켜진 모닥불은 밤의 어둠 속에서 밝기 반경을 잘라냅니다. 불 주변은 낮처럼 밝고, 멀어질수록 어둠이 부드럽게 돌아옵니다(반경은 이전 빛의 두 배이며 장면 위에 색색의 빛무리는 없습니다). Vulkan 경로에서는 밤의 어둠과 모닥불 빛 원을 프래그먼트 셰이더가 계산하므로, 모닥불을 켜도 Cairo 작업이 늘지 않습니다.

## 저장 및 지속성

- **백그라운드 쓰기**: 변경마다 SQLite 저장 스냅샷을 큐에 넣고 대기 스냅샷은 병합됩니다. 「Сохранить и выйти」와 창 닫기는 최신 스냅샷을 기다립니다. 저장 오류 시 게임이 일시정지되고 재시도를 제안합니다.
- **청크 저장**: 8×8 청크는 4×4 서브청크 4줄로 저장되며 변경된 줄만 트랜잭션으로 씁니다. entities, hostiles, mining, fires, boats, drops, water, shoreline, 활성 눈 발자국 등의 필드는 서브청크로 나뉘고 마커 순서로 복원되며 zlib로 압축됩니다.
- **Rust 캐시**: 활성 엔티티/채굴/눈 발자국은 엔진에 있고, 5×5 창을 벗어난 청크는 압축 캐시(`animals`, `iron_ore`, `tree_colors`, `snow_tracks` 포함)로 들어갑니다. 캐시도 서브청크로 분할되어 변경된 부분만 다시 씁니다.
- **마이그레이션**: 구버전 저장은 로드 시 이전됩니다(보조 손과 방어구 슬롯, 옛 `wool_armor`, 눈층과 발자국). 옛 `world.json`/`game-state.json`은 SQLite로 가져와 백업으로 보관합니다.
- **사망**: 「Возродиться」로 스폰 근처에서 체력/배고픔 가득 복귀합니다. 기본적으로 인벤토리가 사망 위치에 떨어지며 같은 칸 또는 인접 칸에서 줍습니다(전체 드롭을 담을 공간 필요, 유니크 도구는 복제되지 않음). 「Сохранять инвентарь」로 드롭을 끌 수 있으며 생성 시 또는 「Редактировать」에서 변경합니다.

## 렌더링과 성능

- **Vulkan 경로**(Linux/BSD의 GTK+Cairo 및 Vulkan 사용 가능 시): 지면, 물/해안/얼음, 스프라이트를 인스턴스 쿼드로 제출해 오프스크린 렌더링 후 한 번의 Cairo 호출로 화면에 출력합니다. 빗방울, 눈송이, 떨어지는 잎도 GPU 인스턴스이며 밤의 어둠과 모닥불 빛 원은 같은 셰이더의 uniform이라, 눈이 오거나 모닥불을 켜도 프레임 비용이 변하지 않습니다. 아틀라스 UV와 정적 지면 레이어를 캐시하고 프레임 메모리를 재사용하며 눈 레이어는 상태/뷰포트별로 캐시합니다.
- **폴백**: macOS/Windows 또는 Vulkan이 없으면 Cairo/Glimmer를 사용하며 게임플레이는 동일합니다.
- **컬링**: Rust가 보수적 가시 엔티티/드롭 인덱스를 반환하고, GTK/Cairo에서는 불투명 스프라이트 픽셀에 완전히 가려진 객체를 두 번째 패스로 건너뜁니다(PNG 알파 캐시, 그리기 순서, 애니메이션 고려, 플레이어 항상 유지). 드로잉만 필터링합니다.
- **측정**: CPU 액션 처리량은 원본 대비 ≈5배(`bin/bench-cpu`), GPU 프레임은 기존 Cairo 경로보다 ≈2.5배 빠릅니다(`bin/bench-frame`: Vulkan 0.77ms + 1.00ms 블릿 vs Cairo 2.48ms).
- **통계**: FPS 카운터가 항상 왼쪽 위에 표시되며 실제 렌더링 속도인 단일 FPS 값만 보여 줍니다(게임 로직은 여전히 30Hz).
- **애니메이션**: 게임 로직은 30Hz로 동작하지만, 월드 안에서는 프레임 비용이 허용하는 만큼 빠르게 화면을 다시 그립니다(왼쪽 위 FPS 카운터가 실제 렌더링 속도이므로 최적화가 그대로 보입니다). 정적/일시정지 화면은 계속 다시 그리지 않으며, 날씨와 낙엽은 최대 15Hz. 눈 레이어와 발자국은 Numo::NArray가 설치되어 있으면 벡터화됩니다(`SURVIVE_NO_NUMO=1`로 비활성). JIT는 월드를 연 뒤 지연 활성화(`SURVIVE_JIT=0` 비활성화).
- **리소스**: 월드를 나가면 텍스처, Cairo 표면, 스프라이트를 해제하고, 게임 종료 시 사운드 프로세스를 분리·중지합니다.

## 설정과 현지화

설정 창(`lib/settings_window.rb`)은 일반, 그래픽, 오디오, 조작, 언어, 접근성 섹션을 가집니다. `lib/settings_manager.rb`가 `$XDG_CONFIG_HOME/survive/settings.json`(또는 플랫폼 설정 디렉터리)에 저장하고 즉시 적용합니다: 전체 화면, 툴팁, 포커스 이탈 시 일시정지, 렌더 거리, 입자(「Минимум」/「Уменьшено」/「Все」), 부드러운 조명, 음량, 감도, 마우스 반전, 자동 점프, 자막, 고대비, 화면 흔들림, 언어.

- **41개 언어** 지원(`locales/*-language.json`), 언어 이름은 항상 원래 표기로 표시됩니다.
- 기본 인터페이스 언어는 러시아어이며 게임이 임의로 스페인어 등으로 바뀌지 않습니다.
- 언어 파일에는 현지 번역만 들어가며, 없는 키는 러시아어 원본 사전으로 대체됩니다(영어는 완전한 자체 사전). 따라서 영어가 다른 언어로 새지 않습니다. 검증: `ruby bin/check-locales`.
- 효과음과 환경음은 `lib/sound_player.rb`가 플랫폼 오디오 백엔드로 재생합니다.

## 플랫폼 지원

`lib/platform.rb`가 OS 감지, 네이티브 라이브러리 검색(`.so`/`.dylib`/`.dll`, Homebrew), 설정/데이터/캐시 디렉터리, 실행 파일 검색, 오디오 백엔드, 엔진 라이브러리 이름을 격리합니다.

- **Linux/BSD**: Cairo가 있으면 GTK/Cairo 네이티브 경로 사용; Wayland 데스크톱 항목과 `Game.png` 아이콘 자동 등록.
- **macOS/Windows**: Glimmer/LibUI 경로 사용. 런처 `bin/run` / `bin/run.bat`; 빌드 `bin/build-rust-engine` / `.bat`; 패키징 `bin/package-release` / `.bat`.
- 아이콘은 투명 PNG 이모지 스프라이트로 GTK에서는 Cairo, 다른 플랫폼은 Glimmer `image`를 사용합니다.

## 개발

```text
lib/          Ruby 게임 코드(세션, 인벤토리, 렌더링, 메뉴, 설정)
locales/      JSON 현지화 사전
assets/       스프라이트, 아이콘, 사운드, 지면 텍스처
rust_engine/  Rust 엔진(로직, 청크, 가시성, Vulkan 렌더러)
bin/          런처, 빌드/패키징, 벤치마크, 에셋 생성기
test/         Minitest(Ruby) 및 Python 내비게이션 테스트
```

**언어 경계**

각 언어는 한 가지 일만 합니다. 게임 규칙은 C나 Python 계층에 두지 않습니다.

| 언어 | 역할 | 위치 |
| --- | --- | --- |
| **Ruby** | 게임 진행과 UI: 세션 상태, 인벤토리와 아이템, 제작 레시피, 메뉴, 설정과 현지화, 저장 조율, 입력, HUD 그리기(Cairo/Glimmer), 사운드 재생 | `lib/`, `bin/`(Ruby 스크립트) |
| **Rust** | 게임 엔진: 상태와 규칙(`game/mod.rs`), 월드 생성(`game/world.rs`), 날씨·눈·낙엽(`game/weather.rs`), 청크 패킹(`game/storage.rs`), 몹 시뮬레이션·스폰·수면 빨리감기(`game/ai.rs`), 플레이어 행동(`game/actions.rs`), 엔진 테스트(`game/tests.rs`), Vulkan 렌더러(`renderer.rs`), 가시성 컬링(`visibility.rs`), Ruby FFI 진입점(`lib.rs`) | `rust_engine/src/` |
| **C** | 저수준 몹 AI만: 배회/회피/풀뜯기 결정, Python으로 학습한 가중치를 쓰는 국소 Dijkstra 내비게이션과 불 회피, 그리고 그 모델의 안정화(빛 등급, 히스테리시스). 게임 규칙, 렌더링, 시뮬레이션 루프는 없음 | `rust_engine/native/mob_ai.c` + `mob_ai.h` |
| **Python** | 오프라인 학습 전용: 내비게이션과 불 회피 가중치를 학습해 `$XDG_CACHE_HOME/survive/<model>/model.json`에 캐시합니다. 공용 퍼셉트론, 잠금, 원자적 교체, 캐시 무효화는 `mob_learning.py`에 있고, 다이제스트가 학습 스크립트와 이 모듈을 모두 포함하므로 Python 소스가 바뀔 때만 다시 학습합니다. 캐시가 유효하면 Ruby 워커가 Python을 실행하지 않고 가중치를 설치합니다(학습기 실행 대신 약 0.3ms) | `rust_engine/native/mob_learning.py`, `train_navigation.py`, `train_fire_avoidance.py` |

`bin/launcher-windows.c`는 Windows 네이티브 진입점(`SurviveGame.exe`가 `bin\run.bat` 실행)이며 패키징 인프라로 게임 로직이 아닙니다.

**빌드와 테스트**

```sh
bash bin/build-rust-engine
PATH="/usr/bin:/bin:$PATH" RUBY=/usr/bin/ruby \
  cargo test --release --manifest-path rust_engine/Cargo.toml

bash bin/check-locales
GEM_PATH="$HOME/.local/share/gem/ruby/3.3.0:$HOME/.local/share/gem/bundle/ruby/3.3.0" \
  /usr/bin/ruby test/shearing_armor_test.rb

/usr/bin/ruby bin/bench-cpu
/usr/bin/ruby bin/bench-frame
python3 test/mob_navigation_test.py
```

각 `test/*_test.rb`는 독립된 Minitest 스위트입니다. YJIT/RJIT 없는 CRuby에서는 JIT 헬퍼가 인터프리터로 대체되며 테스트는 통과합니다.

**에셋 재생성**

- `ruby bin/build-animation-frames` — 플레이어, 동물, 털 깎인 `animal_sheared_*` 양 프레임(ImageMagick).
- `ruby bin/build-leaf-sprites` — 낙엽(ImageMagick).
- `ruby bin/build-season-sprites` — 계절 나무(ChunkyPNG + ImageMagick).
- `ruby bin/build-hostile-sprites` — 적 몬스터 프레임(ChunkyPNG).

캐릭터, 동물, 오브젝트, 아이템 스프라이트는 자체 제작 2D 일러스트입니다. 지면은 Poly Haven의 [Aerial Grass Rock](https://polyhaven.com/a/aerial_grass_rock) 축소 텍스처([CC0](https://polyhaven.com/license))를 사용합니다.

## 환경 변수

| 변수 | 용도 |
| --- | --- |
| `SURVIVE_JIT=0` | 지연 YJIT/RJIT 활성화 비활성화 |
| `SURVIVE_STARTUP_TIMING=1` | Ruby 로딩 / 창 / 첫 프레임 시간 출력 |
| `LIBCLANG_PATH` | 엔진 빌드 시 `libclang` 경로 |
| `RUBY`, `CARGO`, `CC`, `CXX` | 스크립트가 쓰는 도구 재정의 |
| `BUNDLE_PATH` | Bundler gem 디렉터리 재정의 |
| `RAYON_NUM_THREADS` | Rayon 스레드 수 제한 |
| `WAYLAND_DISPLAY` | Linux에서 Wayland 창/아이콘 경로 감지 |
| `GDK_BACKEND` | Wayland 세션에서는 분수 배율에서의 느린 렌더링을 피하려고 게임이 X11(XWayland)을 선택합니다. `GDK_BACKEND=wayland`로 변경 |
| `SURVIVE_NO_NUMO` | 눈 레이어의 Numo::NArray 가속 비활성화(순수 Ruby 경로로 대체) |
