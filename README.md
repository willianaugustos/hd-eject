# HD Eject

[Português](#português) | [English](#english)

## Português

Utilitário nativo para a Barra de Menus do macOS que ajuda a ejetar HDs e SSDs externos **sem usar ejeção forçada (`force`)**.

Quando um disco está ocupado, o **HD Eject** identifica os apps e processos que estão segurando o volume, permite alternar rapidamente para eles ou finalizá-los e **ejeta o disco automaticamente** assim que todos forem liberados.

### Funcionalidades

- **Menu Bar App (`LSUIElement`):** roda de forma leve na Barra de Menus, sem aparecer no Dock.
- **Ejetar e Ejetar todos:** tenta `diskutil eject` em um disco específico ou em todos os discos externos montados.
- **Detecção de bloqueios (`lsof` + `diskutil`):**
  - Mapeia sub-processos (ex.: `zsh` → **Terminal**, `Code Helper` → **Visual Studio Code**) para o app dono com ícone real.
  - **Alternar:** traz apps com janela para a frente para você salvar e fechar com segurança.
  - **Finalizar:** encerra extensões sem janela (ex.: `Intents`, `ServiceExtension`) e processos em segundo plano do seu usuário.
  - **Parar serviço (`LaunchAgent`):** detecta serviços em `~/Library/LaunchAgents` e usa `launchctl bootout` para desligar graciosamente sem o `KeepAlive` reiniciar o processo (retornando no próximo boot/login).
- **Integração com Colima / Lima:** agrupa `colima`, `limactl`, VM, `ssh` e `sftp-server` sob um único item **Colima** e oferece o botão **Parar Colima** (`colima stop` com detecção automática de `COLIMA_HOME`).
- **Auto-ejeção:** monitora os bloqueios a cada 1 segundo e dispara `diskutil eject` automaticamente quando a lista zera.

### Requisitos

- macOS 14 (Sonoma) ou superior
- Swift 6 (Xcode ou Command Line Tools instalados)

### Instalação (com início automático no sistema)

```bash
chmod +x install.sh uninstall.sh
./install.sh
```

O instalador:
- Compila o app em release e instala em `/Applications/HDEject.app` (com assinatura local ad-hoc)
- Configura o `LaunchAgent` em `~/Library/LaunchAgents/local.willian.HDEject.plist` para iniciar automaticamente ao fazer login
- Verifica os utilitários necessários (`/usr/sbin/lsof`, `/usr/sbin/diskutil`, `/bin/launchctl`)

> Na primeira ejeção, caso o macOS solicite acesso a **Volumes Removíveis**, clique em **Permitir**. O app não precisa de `sudo` nem de Acesso Total ao Disco para uso normal.

Para desinstalar e remover o início automático:

```bash
./uninstall.sh
```

### Apenas compilar e testar localmente

```bash
chmod +x build.sh
./build.sh
open dist/HDEject.app
```

### Estrutura do projeto

- `Package.swift` — definição do pacote SwiftPM (zero dependências externas)
- `Resources/Info.plist` — metadados do bundle (`LSUIElement = true`)
- `Sources/HDEject/HDEjectApp.swift` — entrada do app (`MenuBarExtra`)
- `Sources/HDEject/PopoverView.swift` — interface do popover na Barra de Menus
- `Sources/HDEject/DriveStore.swift` — estado dos discos, polling e auto-ejeção
- `Sources/HDEject/DiskService.swift` — listagem de volumes externos e `diskutil eject`
- `Sources/HDEject/LockInspector.swift` — inspeção de processos via `lsof`, resolução de apps, LaunchAgents e controle do Colima
- `build.sh` — script de build em release e empacotamento do `.app`
- `install.sh` / `uninstall.sh` — instalador e desinstalador com LaunchAgent

---

## English

Native macOS Menu Bar utility that helps you eject external HDDs and SSDs **without using force eject (`force`)**.

When a drive is busy, **HD Eject** identifies the apps and processes holding the volume, lets you quickly switch to or terminate them, and **automatically ejects the drive** as soon as all blockers are cleared.

### Features

- **Menu Bar App (`LSUIElement`):** runs lightly in the Menu Bar without appearing in the Dock.
- **Eject and Eject All:** runs `diskutil eject` on a specific drive or on all mounted external drives.
- **Lock detection (`lsof` + `diskutil`):**
  - Maps subprocesses (e.g., `zsh` → **Terminal**, `Code Helper` → **Visual Studio Code**) to their owning app with its real icon.
  - **Switch (`Alternar`):** brings windowed apps to the front so you can save and close them safely.
  - **Terminate (`Finalizar`):** stops windowless extensions (e.g., `Intents`, `ServiceExtension`) and background processes owned by your user.
  - **Stop service (`Parar serviço` / `LaunchAgent`):** detects services in `~/Library/LaunchAgents` and uses `launchctl bootout` to stop them gracefully without `KeepAlive` restarting them (they return on the next boot/login).
- **Colima / Lima integration:** groups `colima`, `limactl`, VM, `ssh`, and `sftp-server` under a single **Colima** item and provides a **Stop Colima (`Parar Colima`)** button (`colima stop` with automatic `COLIMA_HOME` detection).
- **Auto-eject:** polls blockers every 1 second and automatically triggers `diskutil eject` when the list reaches zero.

### Requirements

- macOS 14 (Sonoma) or later
- Swift 6 (Xcode or Command Line Tools installed)

### Installation (with launch at login)

```bash
chmod +x install.sh uninstall.sh
./install.sh
```

The installer:
- Builds the app in release mode and installs it to `/Applications/HDEject.app` (with local ad-hoc signing)
- Configures the `LaunchAgent` at `~/Library/LaunchAgents/local.willian.HDEject.plist` to launch automatically at login
- Verifies required utilities (`/usr/sbin/lsof`, `/usr/sbin/diskutil`, `/bin/launchctl`)

> On the first eject, if macOS asks for access to **Removable Volumes**, click **Allow**. The app does not require `sudo` or Full Disk Access for normal use.

To uninstall and remove launch at login:

```bash
./uninstall.sh
```

### Build and test locally only

```bash
chmod +x build.sh
./build.sh
open dist/HDEject.app
```

### Project structure

- `Package.swift` — SwiftPM package definition (zero external dependencies)
- `Resources/Info.plist` — bundle metadata (`LSUIElement = true`)
- `Sources/HDEject/HDEjectApp.swift` — app entry point (`MenuBarExtra`)
- `Sources/HDEject/PopoverView.swift` — Menu Bar popover interface
- `Sources/HDEject/DriveStore.swift` — drive state, polling, and auto-eject logic
- `Sources/HDEject/DiskService.swift` — external volume listing and `diskutil eject`
- `Sources/HDEject/LockInspector.swift` — process inspection via `lsof`, app resolution, LaunchAgents, and Colima control
- `build.sh` — release build and `.app` packaging script
- `install.sh` / `uninstall.sh` — installer and uninstaller with LaunchAgent
