# HD Eject

Utilitário nativo para a Barra de Menus do macOS que ajuda a ejetar HDs e SSDs externos **sem usar ejeção forçada (`force`)**.

Quando um disco está ocupado, o **HD Eject** identifica os apps e processos que estão segurando o volume, permite alternar rapidamente para eles ou finalizá-los e **ejeta o disco automaticamente** assim que todos forem liberados.

## Funcionalidades

- **Menu Bar App (`LSUIElement`):** roda de forma leve na Barra de Menus, sem aparecer no Dock.
- **Ejetar e Ejetar todos:** tenta `diskutil eject` em um disco específico ou em todos os discos externos montados.
- **Detecção de bloqueios (`lsof` + `diskutil`):**
  - Mapeia sub-processos (ex.: `zsh` → **Terminal**, `Code Helper` → **Visual Studio Code**) para o app dono com ícone real.
  - **Alternar:** traz apps com janela para a frente para você salvar e fechar com segurança.
  - **Finalizar:** encerra extensões sem janela (ex.: `Intents`, `ServiceExtension`) e processos em segundo plano do seu usuário.
  - **Parar serviço (`LaunchAgent`):** detecta serviços em `~/Library/LaunchAgents` e usa `launchctl bootout` para desligar graciosamente sem o `KeepAlive` reiniciar o processo (retornando no próximo boot/login).
- **Integração com Colima / Lima:** agrupa `colima`, `limactl`, VM, `ssh` e `sftp-server` sob um único item **Colima** e oferece o botão **Parar Colima** (`colima stop` com detecção automática de `COLIMA_HOME`).
- **Auto-ejeção:** monitora os bloqueios a cada 1 segundo e dispara `diskutil eject` automaticamente quando a lista zera.

## Requisitos

- macOS 14 (Sonoma) ou superior
- Swift 6 (Xcode ou Command Line Tools instalados)

## Instalação (com início automático no sistema)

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

## Apenas compilar e testar localmente

```bash
chmod +x build.sh
./build.sh
open dist/HDEject.app
```

## Estrutura do projeto

- `Package.swift` — definição do pacote SwiftPM (zero dependências externas)
- `Resources/Info.plist` — metadados do bundle (`LSUIElement = true`)
- `Sources/HDEject/HDEjectApp.swift` — entrada do app (`MenuBarExtra`)
- `Sources/HDEject/PopoverView.swift` — interface do popover na Barra de Menus
- `Sources/HDEject/DriveStore.swift` — estado dos discos, polling e auto-ejeção
- `Sources/HDEject/DiskService.swift` — listagem de volumes externos e `diskutil eject`
- `Sources/HDEject/LockInspector.swift` — inspeção de processos via `lsof`, resolução de apps, LaunchAgents e controle do Colima
- `build.sh` — script de build em release e empacotamento do `.app`
- `install.sh` / `uninstall.sh` — instalador e desinstalador com LaunchAgent
