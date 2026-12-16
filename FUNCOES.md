# Manual Completo de Funções — CLI Master Win

Este documento detalha todas as funcionalidades disponíveis nas **6 abas** do [driver-backup.ps1](driver-backup.ps1) (`v2.0.1`), servindo como guia de referência técnica para uso em bancada e manutenção dos arquivos modulares em `scripts/` e `apps/`.

---

## Visão Geral da Interface e Arquitetura
- **Janela Principal (`920 x 744`)**: Interface WinForms nativa com borda contínua adaptável ao tema, cabeçalho com detecção de Sistema Operacional/Build/Arquitetura/Fabricante/Modelo, badge de privilégio (`Administrador [OK]`) e seletor de tema (**Automático**, **Escuro** e **Claro**).
- **Modos de Execução**:
  - **Local**: Detecta `$PSCommandPath` e consome recursos locais (`scripts\`, `apps\`, `libs\`, `tools\`).
  - **Remoto (`irm ... | iex`)**: Carrega DLLs em memória via NuGet (com limpeza automática de temporários) e baixa perfis `.ps1`, listas de apps `.ps1` e ferramentas diretamente do repositório GitHub sem deixar arquivos residuais de script no disco.

---

## 1. Aba **Backup**
- Carregamento assíncrono de drivers de terceiros instalados no Windows via `Get-WindowsDriver -Online` (usando Runspace em segundo plano para não travar a janela).
- Classificação automática por categoria (`Vídeo`, `Rede`, `Áudio`, `Bluetooth`, `Outros`) com botões **Marcar Todos** e **Desmarcar Todos** respeitando o filtro ativo.
- Perfis de nome de pasta (`Detectar automaticamente`, `Windows 11`, `Windows 10`, `Personalizado...`) e detecção automática de unidades locais e removíveis (priorizando unidades diferentes de `C:\`).
- Alerta pré-formatação caso o destino esteja na unidade do sistema (`C:\`) e proteção contra sobrescrita de backups existentes (*Atualizar/Sobrescrever*, *Criar nova pasta numerada `_2`* ou *Cancelar*).
- Exportação direta para pastas legíveis (`<Categoria>_<Fabricante>_<Driver>`) e geração de `info-backup.txt` com metadados da máquina e atalhos para **Abrir Pasta** e **Ver Informações**.

---

## 2. Aba **Restaurar Drivers**
- Validação automática da pasta de backup através do arquivo `info-backup.txt` (aceita tanto a pasta raiz quanto a subpasta específica; caso haja múltiplos backups na raiz, orienta a selecionar a subpasta desejada).
- Filtro por categoria (`Todos`, `Vídeo`, `Rede`, `Áudio`, `Bluetooth`, `Outros`) e seleção individual.
- Instalação silenciosa e assíncrona via `pnputil.exe` com barra de progresso e log detalhado para **Restaurar Tudo** ou **Restaurar Selecionados**.

---

## 3. Aba **Otimização** (Perfis Modulares `scripts/` + Debloat Modular `apps/` + MAS)

> [!NOTE]
> Controles exclusivos de **Energia** (Equilibrado, Alto Desempenho, Desempenho Máximo, Hibernação, Inicialização Rápida), **Windows Update** (Padrão, Apenas Segurança, Desativar, Pausa 20 anos) e **Windows Defender** (Tempo Real, Limitar CPU, Varredura Rápida) ficam dedicados na **[5. Aba Sistema](#5-aba-sistema)**.

### A. Perfis Modulares de Otimização (`scripts/*.ps1`)
- **Modo Local**: Lê diretamente `scripts\*.ps1` na pasta da ferramenta.
- **Modo Remoto**: Consulta a API do GitHub (`repos/marllonferreira/CLI-Master-Win/contents/scripts`) e baixa os perfis `.ps1` disponíveis.
- **Metadados no Cabeçalho**: As primeiras 15 linhas de cada `.ps1` são analisadas para extrair `# Titulo:` e `# Desc:` (ou `# Descrição:`). Caso omitidos, usa o nome do arquivo como fallback.

```powershell
# Titulo: Exemplo de Perfil de Bancada
# Desc: Descrição amigável exibida no painel de detalhes da interface.
```

### B. Debloat Modular de Aplicativos (`apps/microsoft-apps.ps1` e `apps/terceiros-apps.ps1`)
Em vez de listas fixas embutidas no código principal, os aplicativos são carregados dinamicamente de dois arquivos externos na pasta **`apps/`**:
- **`apps/microsoft-apps.ps1`**: Lista de aplicativos nativos da Microsoft.
- **`apps/terceiros-apps.ps1`**: Lista de aplicativos de terceiros e bloatwares OEM.
- **Compatibilidade Direta com WinScript**: Basta exportar o código bruto do WinScript e colar integralmente dentro do respectivo arquivo `.ps1`. O motor (`Parse-DebloatAppScript`) extrai automaticamente os padrões de pacotes de arrays `$debloatIds = @(...)` ou `$packages = @(...)`, ignora funções auxiliares duplicadas e ignora prompts de reinicialização no final do arquivo.
- **Nomes Amigáveis Automáticos**: A função `ConvertTo-FriendlyAppName` limpa asteriscos e prefixos técnicos (como `Microsoft.`, `MicrosoftCorporationII.`, `Windows`) e separa palavras em CamelCase, exibindo o nome legível acompanhado do ID original entre colchetes no modal **Escolher Apps...** (ex.: `Windows Maps` -> `Maps [Microsoft.WindowsMaps]`).

### C. Controles da Interface & Ordem de Execução (Aba 3)
1. **Barra Superior**:
   - **Buscar**: Filtra perfis em tempo real por título, nome do arquivo `.ps1` ou descrição.
   - **Limpar Seleção**: Desmarca o perfil selecionado e limpa a busca (ideal para rodar apenas o Debloat de Apps ou o MAS).
   - **Atualizar Lista**: Recarrega os perfis da pasta `scripts/` (local ou GitHub) sem reiniciar o programa.
   - **Indicador de Origem**: Exibe `Local (scripts)` ou `Remoto (GitHub)` com a contagem de perfis encontrados.
2. **Lista Paginada & Painel de Detalhes**:
   - Exibe **6 perfis por página** com navegação `< Anterior` / `Próxima >`.
   - Ao clicar em um perfil, exibe o título completo, nome do arquivo, descrição e habilita o botão **Ver Código do Script...** (abre uma janela modal redimensionável com o código-fonte completo e botão **Copiar Código**).
3. **Opções Inferiores & Ordem Garantida de Execução**:
   Ao clicar em **Executar no PowerShell**, o script temporário `%TEMP%\CLI-Master-Win-Otimizacao.ps1` é montado e executado na seguinte ordem exata:
   1. **Perfil selecionado** (`scripts\*.ps1`), caso algum esteja selecionado.
   2. **Apps Nativos Microsoft** (`apps\microsoft-apps.ps1`), aplicando somente os pacotes marcados no modal `Escolher Apps...`.
   3. **Apps de Terceiros / OEM** (`apps\terceiros-apps.ps1`), aplicando somente os pacotes marcados no modal `Escolher Apps...`.
   4. **Executar MAS (Ativação Win/Office)**: Executa `irm https://get.activated.win | iex`, se marcado.
   5. **Reiniciar Windows Explorer ao finalizar**: Desmarcado por padrão; quando marcado, reinicia o `explorer.exe` **sempre como última etapa**.
   6. **Revisão e Fechamento Automático**: A janela dedicada do PowerShell (`powershell.exe -NoProfile -ExecutionPolicy Bypass -File ...`) pausa ao final (`Pause`) para revisão do log e fecha automaticamente ao pressionar `Enter`.

### D. Funções Auxiliares Embutidas (Disponíveis para `scripts/` e `apps/`)
Todo script executado pela aba Otimização já dispõe nativamente das seguintes funções auxiliares:
- `Remove-Packages -Packages <string[]> [-IncludeProvisioned]`: Remove pacotes AppX de todos os usuários e provisionados.
- `Set-AdapterDns -Name <string> -Primary <string> -Secondary <string>`: Configura DNS IPv4 nos adaptadores físicos ativos.
- `Set-PowerPlan -Name <string> -Guid <string>`: Duplica (se necessário) e ativa um plano de energia pelo GUID.
- `Set-RegValue -Path <string> -Name <string> -Value <object> [-Type <REG_DWORD|REG_SZ|...>]`: Cria/altera chaves no Registro via `reg add`.
- `Set-ServiceStartup -Name <string[]> -Type <Automatic|Manual|Disabled> [-Stop]`: Altera o tipo de inicialização e opcionalmente para serviços.
- `Set-TaskState -Name <string[]> -Action <Enable|Disable|Remove>`: Gerencia tarefas agendadas no Agendador de Tarefas.

---

## 4. Aba **Interface** (10 ajustes reversíveis)
Todos os itens leem o estado atual do Registro e permitem alternar entre **Ativo** e **Padrão** com 1 clique (além dos botões globais **Reiniciar Explorer** e **Atualizar Status**):

| ID | Recurso | O que faz | Estados |
| :--- | :--- | :--- | :--- |
| `darkmode` | **Modo Escuro (Apps e Sistema)** | Alterna entre o tema escuro e o tema claro para aplicativos e barra de tarefas. | `Escuro` / `Claro` |
| `classicmenu` | **Menu de Contexto Clássico (Windows 10)** | No Windows 11, alterna entre o menu completo clássico e o menu moderno reduzido. | `Clássico (Win10)` / `Padrão (Win11)` |
| `photoviewer` | **Visualizador de Fotos Clássico** | Habilita o Visualizador de Fotos clássico do Windows na lista 'Abrir com' (via `PhotoViewer.dll`). | `Ativo` / `Padrão` |
| `filextensions` | **Mostrar Extensões de Arquivos** | Exibe extensões conhecidas (`.exe`, `.pdf`, `.jpg`, `.txt`) no Explorador de Arquivos. | `Visíveis` / `Ocultas` |
| `endtask` | **Botão 'Finalizar Tarefa' na Barra** | Adiciona 'Finalizar Tarefa' ao clicar com o botão direito em apps na barra de tarefas. | `Ativo` / `Padrão` |
| `hiddenfiles` | **Mostrar Arquivos e Pastas Ocultas** | Exibe arquivos e pastas ocultas (como `AppData` e `ProgramData`) no Explorer. | `Visíveis` / `Ocultos` |
| `taskbarleft` | **Barra de Tarefas à Esquerda (Win11)** | Alinha os ícones da barra de tarefas à esquerda (estilo Windows 10) ou ao centro. | `Esquerda` / `Centro` |
| `recentapps` | **Ocultar Apps Recentes no Iniciar** | Remove a seção 'Adicionados recentemente' no Menu Iniciar. | `Ocultos` / `Visíveis` |
| `settingshome` | **Ocultar Página Inicial das Configurações** | Remove a aba 'Início' (com recomendações) das Configurações do Windows 11. | `Oculta` / `Visível` |
| `homegallery` | **Remover Início e Galeria do Explorer** | Oculta Início e Galeria do painel esquerdo e abre direto em 'Este Computador'. | `Removidos` / `Padrão` |

---

## 5. Aba **Sistema**
Painel de controle direto (lê o estado atual do Windows e aplica/reverte imediatamente):

1. **Plano de Energia**: Alterna entre *Equilibrado (Balanced)*, *Alto Desempenho* e *Desempenho Máximo (Ultimate)* via `powercfg` (duplicando o esquema automaticamente caso esteja oculto).
2. **Política do Windows Update**: Alterna entre *Padrão do Windows*, *Apenas Segurança* (adia atualizações de recursos por 365 dias e qualidade por 4 dias) e *Desativar Updates* (`NoAutoUpdate = 1` + serviço `wuauserv` desativado), além de atalhos para *Verificar Atualizações* (`ms-settings:windowsupdate-action`) e *Liberar Pausa de 20 Anos* (`7300` dias).
3. **Windows Defender**: Exibe status de Proteção em Tempo Real, Tamper Protection e limite de CPU; permite alternar *Tempo Real* (quando Tamper Protection estiver inativo), *Limitar CPU (25% / 50%)*, iniciar *Varredura Rápida* em nova janela do PowerShell e abrir a *Segurança do Windows*.
4. **Hibernação, Fast Startup e Restauração**: Alterna Hibernação (`powercfg -h on/off`), Inicialização Rápida (`HiberbootEnabled`) e cria Ponto de Restauração manual com 1 clique.

---

## 6. Aba **Hardware** (Diagnóstico + Tempo Real + Sensores + Estresse)
Carrega o inventário via CIM/WMI em segundo plano e inicializa o motor `LibreHardwareMonitorLib.dll` + `HidSharp.dll` (local via `libs\` ou em memória via NuGet):

1. **CPU**: Uso atual (%) via sensor e contador do Windows (`% Processor Utility`), clock médio real (MHz), temperatura, VCore e potência (W) em tempo real, além de modelo, socket, núcleos/threads, clock base e caches L1/L2/L3.
2. **Placa-Mãe**: Modelo do sistema, fabricante/produto/serial da placa-mãe e fabricante/versão/data da BIOS.
3. **Memória**: Uso de RAM em tempo real (GB e %) e seletor individual por pente/slot SMBIOS (capacidade, geração DDR, clock configurado/nominal, clock real do barramento, tensão, fabricante, Part Number e Serial).
4. **GPU**: Uso da GPU (%), temperatura, clock do núcleo e VRAM dedicada/compartilhada usada em tempo real, além de modelo, VRAM total, versão/data do driver e resolução/taxa de atualização.
5. **Discos**: Uso (%), leitura/gravação em MB/s e temperatura em tempo real, inventário de unidades físicas (modelo, capacidade, tipo/barramento NVMe/SATA, firmware, serial e saúde) e botão **Abrir CrystalDiskInfo (S.M.A.R.T. Completo)** — extrai `tools\CrystalDiskInfo.zip` (ou baixa do GitHub no Modo Remoto) para `%TEMP%\CLI-Master-CrystalDiskInfo`, abre `DiskInfo64.exe`/`DiskInfo32.exe` e limpa tudo automaticamente ao fechar a ferramenta.
6. **Sensores/Estresse**:
   - Painel consolidado de sensores (temperatura atual e pico máximo da CPU, uso, VCore/potência, GPU, discos e RPM das ventoinhas).
   - **Teste de Estresse de CPU** multi-runspace com modos **Multi-Thread (100%)**, **Multi-Thread (50%)** e **Single-Thread (1 Thread)**, cronômetro ao vivo e **Trava térmica automática (`92°C`)** ativada por padrão (interrompe o teste caso a CPU permaneça em `>= 92°C` por 2 leituras consecutivas / ~3s).
   - Rodapé com **Exportar Relatório (.txt)**, **Atualizar Hardware** e checkbox **Tempo Real** (atualização a cada `1,5s`).
