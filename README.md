# CLI Master Win

Suíte completa com interface gráfica nativa para Windows 10/11 voltada para bancada técnica: **Backup/Restauração de Drivers**, **Otimização Modular (Perfis e Apps `.ps1`)**, **Personalização de Interface**, **Controle de Sistema** e **Diagnóstico/Estresse de Hardware**, com seletor de tema (**Automático**, **Escuro** e **Claro**), funcionando em **Modo Local** (pendrive/pasta) e **Modo Remoto via Git**.

O núcleo da interface reside em **um único arquivo** (`driver-backup.ps1`), complementado pelas pastas modulares **`scripts/`** (perfis de otimização `.ps1`), **`apps/`** (listas de remoção de aplicativos `.ps1` do WinScript), **`libs/`** (sensores de hardware) e **`tools/`** (utilitários portáteis). Para facilitar a execução local por duplo clique em máquinas com restrição de `ExecutionPolicy`, o repositório também inclui o atalho `Iniciar.bat`.

---

## Modo A: Execução Remota via Git (Sem mídia física)

Como roda diretamente em memória, **não é bloqueado pela `ExecutionPolicy` do PowerShell** e não precisa do `Iniciar.bat`. Os perfis da pasta `scripts/`, as listas de apps da pasta `apps/`, as DLLs de sensores e o CrystalDiskInfo são carregados automaticamente sob demanda.

1. Abra o **PowerShell como Administrador** na máquina alvo (com acesso à internet).
2. Execute o comando abaixo:

```powershell
irm "https://raw.githubusercontent.com/marllonferreira/CLI-Master-Win/main/driver-backup.ps1" | iex
```

---

## Modo B: Execução Local (Pendrive, HD externo ou pasta)

1. Copie `driver-backup.ps1`, `Iniciar.bat` e as pastas `scripts/`, `apps/`, `libs/` e `tools/` para a mesma pasta (ou para o pendrive).
2. Dê um **duplo clique em `Iniciar.bat`**.
   - O `Iniciar.bat` desbloqueia automaticamente o `.ps1` (`Unblock-File`) e inicia o PowerShell com `-ExecutionPolicy Bypass -STA`.
   - Caso não esteja como Administrador, o próprio `driver-backup.ps1` solicitará a elevação automática.

*(Opcional: se preferir rodar direto sem o `.bat`, abra o PowerShell e execute: `powershell -NoProfile -ExecutionPolicy Bypass -STA -File ".\driver-backup.ps1"`).*

---

## Funcionalidades (6 Abas)

> Consulte o manual técnico completo com todos os detalhes em **[FUNCOES.md](FUNCOES.md)**.

1. **Backup**:
   - Carrega os drivers de terceiros em segundo plano (sem travar a tela), já marcados por padrão para backup completo ou filtráveis por categoria (`Vídeo`, `Rede`, `Áudio`, `Bluetooth`, `Outros`).
   - Proteção contra sobrescrita caso a pasta de destino já exista (atualizar, criar `_2` ou cancelar) e alerta pré-formatação caso o destino seja a unidade do sistema (`C:\`).
   - Salva diretamente com nomes de pasta legíveis (`<Categoria>_<Fabricante>_<Driver>`) sem subpastas extras e gera `info-backup.txt`.
2. **Restaurar Drivers**:
   - Valida se a pasta (ou subpasta única imediata) contém `info-backup.txt` gerado pela ferramenta; caso haja múltiplos backups na mesma pasta raiz, orienta a escolher a subpasta específica.
   - Permite **Restaurar Tudo** ou **Restaurar Selecionados** via `pnputil.exe`.
3. **Otimização (Arquitetura Modular `scripts/` + `apps/`)**:
   - Carrega dinamicamente os perfis `.ps1` armazenados na pasta **`scripts/`** (no Modo Local lê diretamente do disco; no Modo Remoto busca automaticamente via API do GitHub).
   - Extrai `# Titulo:` e `# Desc:` do cabeçalho de cada script, oferecendo **busca em tempo real**, **lista paginada** (6 itens por página), botão **Limpar Seleção** e janela **Ver Código do Script...** (redimensionável e com botão de cópia) para revisão antes de executar.
   - Lê dinamicamente os pacotes de remoção de aplicativos a partir de **`apps/microsoft-apps.ps1`** e **`apps/terceiros-apps.ps1`** (aceitando scripts exportados diretamente do WinScript), gera nomes amigáveis automaticamente a partir do ID e permite seleção individual via modal **Escolher Apps...**.
   - Disponibiliza funções auxiliares nativas (`Remove-Packages`, `Set-AdapterDns`, `Set-PowerPlan`, `Set-RegValue`, `Set-ServiceStartup` e `Set-TaskState`) para todos os scripts `.ps1`.
   - Inclui opções para **Executar MAS (Ativação Win/Office)** e **Reiniciar Windows Explorer ao finalizar** (sempre como última etapa), rodando em uma **nova janela dedicada do PowerShell** que pausa no final para leitura do log e fecha automaticamente ao pressionar `Enter`.
4. **Interface**:
   - Painel dedicado de personalização visual do Windows 10/11 com **detecção de estado atual** e **alternância reversível (1 clique)** para: Modo Escuro/Claro, Menu de Contexto Clássico (Win10/Win11), Visualizador de Fotos Clássico, Extensões de Arquivos, Finalizar Tarefa na barra, Arquivos Ocultos, Barra de Tarefas à esquerda/centro, Apps Recentes no Iniciar, Página Inicial das Configurações e Início/Galeria do Explorer.
5. **Sistema**:
   - Controle direto com leitura de estado atual para **Planos de Energia** (Equilibrado, Alto Desempenho, Desempenho Máximo), **Windows Update** (Padrão, Apenas Segurança, Desativar, Verificar e Pausa de 20 anos), **Windows Defender** (Tempo Real, Limitar CPU, Varredura Rápida), **Hibernação**, **Fast Startup** e **Ponto de Restauração**.
6. **Hardware**:
   - Diagnóstico completo e monitoramento em tempo real dividido em 6 sub-abas: **CPU**, **Placa-Mãe**, **Memória**, **GPU**, **Discos** (NVMe/SATA, Firmware, S.M.A.R.T. e botão integrado para abrir o **CrystalDiskInfo** portátil) e **Sensores & Estresse**.
   - Monitoramento em tempo real de temperaturas, VCore, potência (W), uso de CPU/RAM/GPU, clocks e ventoinhas via `libs\LibreHardwareMonitorLib.dll` (no Modo Remoto, carrega automaticamente em memória e limpa arquivos temporários).
   - Teste de estresse de CPU (**Multi-Thread 100%**, **Multi-Thread 50%** ou **Single-Thread**) com trava térmica automática seletiva (`92°C`) marcada por padrão e exportação de relatório `.txt`.

---

## Estrutura de Pastas

### Estrutura do Repositório
```text
CLI-Master-Win/
├── Iniciar.bat
├── driver-backup.ps1
├── README.md
├── FUNCOES.md
├── libs/
│   ├── HidSharp.dll
│   └── LibreHardwareMonitorLib.dll
├── tools/
│   └── CrystalDiskInfo.zip
├── scripts/
│   └── *.ps1                  (Perfis de otimização com # Titulo: e # Desc:)
└── apps/
    ├── microsoft-apps.ps1     (Lista de apps nativos Microsoft exportada do WinScript)
    └── terceiros-apps.ps1     (Lista de apps de terceiros/OEM exportada do WinScript)
```

### Estrutura de Backup de Drivers Gerada
```text
<Unidade_ou_Pasta_Escolhida>\Backup_Drivers\
└── <win-11>_<Marca>_<Modelo>\
    ├── info-backup.txt
    ├── Video_Intel_Corporation_iigd_dch\
    └── Audio_Realtek_Semiconductor_rtkvhd64\
```
