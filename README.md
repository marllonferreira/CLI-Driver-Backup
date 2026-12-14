# CLI Driver Backup

Ferramenta com interface gráfica nativa para Windows 10/11 que realiza backup completo ou personalizado de drivers (com pastas organizadas e legíveis) e restauração validada por `info-backup.txt`, funcionando em **Modo Local** (pendrive/pasta) e **Modo Remoto via Git**.

Todo o código principal reside em **um único arquivo** (`driver-backup.ps1`). Para facilitar a execução local por duplo clique em máquinas com restrição de `ExecutionPolicy`, o repositório também inclui o atalho `Iniciar.bat`.

---

## Modo A: Execução Remota via Git (Sem mídia física)

Como roda diretamente em memória, **não é bloqueado pela `ExecutionPolicy` do PowerShell** e não precisa do `Iniciar.bat`.

1. Abra o **PowerShell como Administrador** na máquina alvo (com acesso à internet).
2. Execute o comando abaixo:

```powershell
irm "https://raw.githubusercontent.com/marllonferreira/CLI-Driver-Backup/main/driver-backup.ps1" | iex
```

---

## Modo B: Execução Local (Pendrive, HD externo ou pasta)

1. Copie os arquivos `driver-backup.ps1` e `Iniciar.bat` para a mesma pasta (ou para o pendrive).
2. Dê um **duplo clique em `Iniciar.bat`**.
   - O `Iniciar.bat` desbloqueia automaticamente o `.ps1` (`Unblock-File`) e inicia o PowerShell com `-ExecutionPolicy Bypass -STA`.
   - Caso não esteja como Administrador, o próprio `driver-backup.ps1` solicitará a elevação automática.

*(Opcional: se preferir rodar direto sem o `.bat`, abra o PowerShell e execute: `powershell -NoProfile -ExecutionPolicy Bypass -STA -File ".\driver-backup.ps1"`).*

---

## Funcionalidades (5 Abas)

> Consulte o manual completo com todas as funções e descrições detalhadas em **[FUNCOES.md](FUNCOES.md)**.

1. **Backup**:
   - Carrega os drivers de terceiros em segundo plano (sem travar a tela), já marcados por padrão para backup completo ou filtráveis por categoria (`Vídeo`, `Rede`, `Áudio`, `Bluetooth`, `Outros`).
   - Proteção contra sobrescrita caso a pasta de destino já exista (atualizar, criar `_2` ou cancelar) e alerta pré-formatação caso o destino seja a unidade do sistema (`C:\`).
   - Salva diretamente com nomes de pasta legíveis (`<Categoria>_<Fabricante>_<Driver>`) sem subpastas extras e gera `info-backup.txt`.
2. **Restaurar Drivers**:
   - Valida se a pasta (ou subpasta única imediata) contém `info-backup.txt` gerado pela ferramenta; caso haja múltiplos backups na mesma pasta raiz, orienta a escolher a subpasta específica.
   - Permite **Restaurar Tudo** ou **Restaurar Selecionados** via `pnputil.exe`.
3. **Otimização**:
   - Reúne 102 opções organizadas nas 7 categorias oficiais do WinScript (`Ferramentas`, `Debloat`, `Privacidade`, `Telemetria`, `Jogos`, `Desempenho` — incluindo seletores de DNS — e `Vários`), com busca em tempo real e painel de detalhes.
   - Perfis prontos (*Pós-Instalação*, *WinScript Básico*, *Rígido*, *Extremo*, *Remover IA do Windows*, *Remover OneDrive*, *Desativar BitLocker*, *Reparar Sistema*) além do modo *Personalizado (Manual)*.
   - Painel de seleção individual para os 47 apps nativos da Microsoft e 27 apps de terceiros, executando tudo em uma **nova janela dedicada do PowerShell**.
4. **Interface**:
   - Painel dedicado de personalização visual do Windows 10/11 com **detecção de estado atual** e **alternância reversível (1 clique)** para: Modo Escuro/Claro, Menu de Contexto Clássico (Win10/Win11), Visualizador de Fotos Clássico, Extensões de Arquivos, Finalizar Tarefa na barra, Arquivos Ocultos, Barra de Tarefas à esquerda/centro, Apps Recentes no Iniciar, Página Inicial das Configurações e Início/Galeria do Explorer.
5. **Sistema**:
   - Controle direto com leitura de estado atual para **Planos de Energia** (Equilibrado, Alto Desempenho, Desempenho Máximo), **Windows Update** (Padrão, Apenas Segurança, Desativar, Verificar e Pausa de 20 anos), **Windows Defender** (Tempo Real, Limitar CPU, Varredura Rápida), **Hibernação**, **Fast Startup** e **Ponto de Restauração**.

## Estrutura de Pastas Gerada

```text
<Unidade_ou_Pasta_Escolhida>\Backup_Drivers\
└── <win-11>_<Marca>_<Modelo>\
    ├── info-backup.txt
    ├── Video_Intel_Corporation_iigd_dch\
    └── Audio_Realtek_Semiconductor_rtkvhd64\
```
