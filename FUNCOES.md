# Manual Completo de Funções — CLI Master Win

Este documento lista todas as funcionalidades disponíveis nas **6 abas** do [driver-backup.ps1](driver-backup.ps1), servindo como referência para uso e futuras atualizações baseadas no WinScript.

---

## 1. Aba **Backup**
- Carregamento assíncrono de drivers de terceiros instalados no Windows (sem travar a interface).
- Classificação automática por categoria (Vídeo, Rede, Áudio, Bluetooth, Outros) com seleção em lote.
- Perfis de destino (Detectar automaticamente, Windows 11, Windows 10, Personalizado...) e detecção de unidades.
- Alerta de segurança caso o destino esteja na unidade do sistema (C:\) e proteção contra sobrescrita de backups existentes.
- Exportação com pastas legíveis (<Categoria>_<Fabricante>_<Driver>) e geração de info-backup.txt.

## 2. Aba **Restaurar Drivers**
- Validação automática da pasta de backup através do arquivo info-backup.txt.
- Filtro por categoria e opção de **Restaurar Tudo** ou **Restaurar Selecionados** via pnputil.exe.

---

## 3. Aba **Otimização** (101 funções + Debloat de Apps + MAS)

> [!NOTE]
> Controles exclusivos de **Energia** (Equilibrado, Alto Desempenho, Desempenho Máximo, Hibernação, Inicialização Rápida), **Windows Update** (Padrão, Apenas Segurança, Desativar, Pausa 20 anos) e **Windows Defender** (Tempo Real, Limitar CPU, Varredura Rápida) ficam dedicados na aba **[5. Aba Sistema](#5-aba-sistema)** e não são duplicados na lista de Otimização.
>
> **Regra de ordem do MAS**: O controle dedicado **`Executar MAS (Ativação Win/Office)`** (marcado automaticamente no perfil *Pós-Instalação*) é **sempre** executado por último dentre todas as otimizações/DNS/apps — ficando como **penúltima** etapa se `Reiniciar Windows Explorer ao finalizar` estiver marcado, ou **última** caso contrário.

### Perfis Disponíveis
| Perfil | Quantidade de Funções | Descrição |
| :--- | :---: | :--- |
| **Personalizado (Manual)** | 0 | Inicia tudo desmarcado para seleção livre. |
| **Pós-Instalação (Meu Perfil)** | 51 + Apps + MAS | Perfil completo de pós-instalação (inclui debloat, IA, privacidade, telemetria e MAS ao final). |
| **WinScript - Básico** | 20 | Equilíbrio seguro entre privacidade e desempenho mantendo recursos principais. |
| **WinScript - Rígido** | 59 | Bloqueio mais forte de telemetria, permissões de apps e BitLocker. |
| **WinScript - Extremo** | 83 + Apps | Remoção agressiva (inclui Store, Edge, Search e Biometria). Uso avançado. |
| **Remover IA do Windows** | 8 | Remove Copilot, Recall, Click To Do e IA do Paint/Notepad. |
| **Remover OneDrive** | 1 | Desinstala completamente o OneDrive. |
| **Desativar BitLocker** | 1 | Desativa criptografia BitLocker na unidade do sistema. |
| **Reparar Sistema (DISM + SFC)** | 3 | Cria Ponto de Restauração e executa DISM + SFC. |

### Categoria: Ferramentas (7 itens)
| ID | Função | O que faz | Perfis |
| :--- | :--- | :--- | :--- |
| `restorepoint` | **Criar Ponto de Restauração** | Habilita a Proteção do Sistema na unidade do Windows e cria um Ponto de Restauração antes de aplicar qualquer mudança. Altamente recomendado para poder reverter alterações caso algo não saia como esperado. | Pós-Instalação, Reparar Sistema |
| `cleanmgr` | **Limpeza de Disco (cleanmgr)** | Executa o utilitário nativo de Limpeza de Disco do Windows (cleanmgr) em modo automático para remover caches antigos, arquivos de log e resíduos de instalação. | Básico, Extremo, Pós-Instalação, Rígido |
| `cleantemp` | **Limpar Arquivos Temporários** | Apaga arquivos temporários acumulados na pasta do usuário (%TEMP%) e na pasta do sistema (C:\Windows\Temp), liberando espaço em disco sem afetar documentos pessoais. | Básico, Extremo, Pós-Instalação, Rígido |
| `emptyrecycle` | **Esvaziar Lixeira** | Esvazia completamente a Lixeira do Windows de forma silenciosa para liberar espaço imediato. | Pós-Instalação |
| `sfc` | **Verificar Arquivos do Sistema (SFC)** | Executa 'sfc /scannow' para escanear todos os arquivos protegidos do sistema operacional e substituir versões corrompidas ou modificadas. | Básico, Extremo, Reparar Sistema, Rígido |
| `dism` | **Reparar Imagem do Windows (DISM)** | Executa 'DISM /Online /Cleanup-Image /RestoreHealth' para verificar e reparar arquivos corrompidos na imagem base do Windows usando o Windows Update. | Extremo, Reparar Sistema |
| `resetnetwork` | **Redefinir Rede (Winsock / IP / DNS)** | Limpa o cache DNS, redefine o catálogo Winsock e reseta a pilha TCP/IP. Útil para resolver problemas de conexão ou internet lenta. | Extremo |

### Categoria: Debloat (20 itens)
| ID | Função | O que faz | Perfis |
| :--- | :--- | :--- | :--- |
| `consumerfeatures` | **Desativar Recursos de Consumidor** | Impede que o Windows baixe e instale automaticamente aplicativos promocionais sugeridos (como jogos e apps da Microsoft Store) no Menu Iniciar. | Pós-Instalação |
| `hyperv` | **Desativar Hyper-V** | Desabilita a plataforma de virtualização Hyper-V via DISM. Melhora compatibilidade com alguns jogos/anti-cheats e emuladores de terceiros (ex: VirtualBox/Android). | Pós-Instalação |
| `faxscan` | **Desativar Fax e Scanner** | Remove o recurso legado 'FaxServicesClientPackage' do Windows, liberando espaço e eliminando serviços de fax não utilizados. | Pós-Instalação |
| `aiappxpackages` | **Remover Pacotes AppX de IA** | Desinstala pacotes de aplicativos de IA do sistema (Copilot, Windows AI Foundation e Recall) para todos os usuários e remove os pacotes provisionados. | Pós-Instalação, Remover IA |
| `copilot` | **Desativar e Remover Copilot** | Remove o aplicativo Microsoft Copilot, oculta o botão da barra de tarefas e bloqueia a execução do Copilot via políticas do Registro (HKLM e HKCU). | Extremo, Pós-Instalação, Remover IA, Rígido |
| `recall` | **Desativar Windows Recall** | Desabilita o recurso Windows Recall (captura contínua de tela por IA), remove tarefas agendadas de IA e bloqueia o salvamento de snapshots. | Básico, Extremo, Pós-Instalação, Remover IA, Rígido |
| `clicktodo` | **Desativar Click To Do** | Desativa o recurso de IA 'Click To Do' do Windows 11 que analisa textos e imagens na tela para sugerir ações. | Extremo, Pós-Instalação, Remover IA, Rígido |
| `notepadrewrite` | **Remover IA do Bloco de Notas** | Desabilita recursos de Inteligência Artificial e oculta o botão 'Rewrite' (Reescrever com IA) dentro do Bloco de Notas. | Extremo, Pós-Instalação, Remover IA, Rígido |
| `paintai` | **Remover IA do Paint** | Desativa Cocreator, Preenchimento Generativo, Criador de Imagens e Remoção de Fundo por IA no aplicativo Paint. | Extremo, Pós-Instalação, Remover IA, Rígido |
| `aifiles` | **Remover Pastas/Arquivos de IA** | Apaga pastas residuais do Copilot e Windows.Ai localizadas em WindowsApps, SystemApps e LocalAppData. | Extremo, Pós-Instalação, Remover IA, Rígido |
| `xbox` | **Remover Apps e Recursos Xbox** | Desinstala aplicativos Xbox (Xbox App, Game Bar/Overlay, Identity Provider). Não marque se você joga títulos do Xbox Game Pass no PC. | Extremo, Pós-Instalação |
| `onedrive` | **Remover OneDrive Completamente** | Encerra o OneDrive, executa o desinstalador oficial, remove pastas residuais, atalhos do Menu Iniciar, tarefas agendadas e chaves do Registro. | Extremo, Pós-Instalação, Remover OneDrive |
| `debloatedge` | **Otimizar/Debloat Microsoft Edge** | Mantém o Edge instalado, mas desativa telemetria, barra lateral, assistente de compras, recomendações na nova guia e pré-carregamento em segundo plano. | Básico, Extremo, Pós-Instalação, Rígido |
| `debloatbrave` | **Otimizar/Debloat Navegador Brave** | Desativa Brave Rewards (cripto), Brave Wallet, Brave VPN e assistente de IA Leo via políticas do Registro. | Extremo, Pós-Instalação, Rígido |
| `taskbarwidgets` | **Desativar Widgets na Barra de Tarefas** | Oculta o ícone de Widgets/Notícias da barra de tarefas e impede que o painel de Widgets consuma RAM em segundo plano. | Básico, Extremo, Pós-Instalação, Rígido |
| `aicore` | **Remover Núcleo de IA do Windows** | Remove componentes centrais de Inteligência Artificial integrados ao Windows 11, bloqueando pacotes e processos de IA em segundo plano. | Básico, Extremo, Remover IA, Rígido |
| `msstoreupdates` | **Desativar Atualizações da Store** | Desabilita o download e atualização automática de aplicativos em segundo plano pela Microsoft Store. | Extremo, Rígido |
| `microsoftstore` | **Remover Microsoft Store** | Remove completamente a loja Microsoft Store. ATENÇÃO: uso avançado; após remover, não será possível baixar apps da Store facilmente. | Extremo |
| `widgets` | **Desinstalar Pacote de Widgets** | Desinstala completamente o pacote Windows Web Experience (Widgets) do sistema. | Extremo |
| `edge` | **Desinstalar Microsoft Edge** | Remove o navegador Microsoft Edge do sistema. Recomendado apenas se você já utiliza outro navegador (Chrome, Firefox, Brave, etc.). | Extremo |

### Categoria: Privacidade (30 itens)
| ID | Função | O que faz | Perfis |
| :--- | :--- | :--- | :--- |
| `cloudsync` | **Desativar Sincronização na Nuvem** | Desativa a sincronização de temas, senhas, preferências e histórico da conta Microsoft com os servidores da nuvem. | Extremo, Pós-Instalação, Rígido |
| `activityfeed` | **Desativar Histórico de Atividades** | Impede o Windows de registrar e enviar seu histórico de atividades (programas abertos, sites e arquivos recentes) para a Microsoft. | Básico, Extremo, Pós-Instalação, Rígido |
| `automap` | **Desativar Download Automático de Mapas** | Impede que o Windows baixe e atualize pacotes de mapas offline automaticamente em segundo plano. | Extremo, Pós-Instalação, Rígido |
| `biometrics` | **Desativar Biometria (Windows Hello)** | Desabilita o serviço de biometria do Windows. ATENÇÃO: quebra o login por impressão digital e reconhecimento facial (Windows Hello). | Extremo, Pós-Instalação |
| `targetads` | **Desativar Anúncios Direcionados** | Desativa o ID de Publicidade (Advertising ID) e bloqueia a personalização de anúncios e sugestões baseadas no seu uso. | Pós-Instalação |
| `wpbt` | **Desativar WPBT (Binary Table)** | Bloqueia a execução de programas injetados pelo fabricante da placa-mãe/notebook via firmware ACPI na inicialização do Windows. | Básico, Extremo, Rígido |
| `diagaccess` | **Bloquear Acesso a Diagnósticos** | Impede que aplicativos coletem informações de diagnóstico sobre outros apps em execução. | Básico, Extremo, Rígido |
| `aigenerationaccess` | **Bloquear Acesso à Geração de IA** | Bloqueia a permissão para que aplicativos usem modelos locais de geração de IA do Windows. | Básico, Extremo, Rígido |
| `locationaccess` | **Bloquear Acesso à Localização** | Impede que aplicativos acessem a localização geográfica do dispositivo. | Extremo, Rígido |
| `accinfoaccess` | **Bloquear Acesso a Info da Conta** | Impede que aplicativos leiam seu nome, foto e informações da conta Microsoft. | Extremo, Rígido |
| `contactsaccess` | **Bloquear Acesso a Contatos** | Bloqueia o acesso de aplicativos à sua lista de contatos. | Extremo, Rígido |
| `callhistoryaccess` | **Bloquear Histórico de Chamadas** | Impede que aplicativos acessem o histórico de chamadas telefônicas. | Extremo, Rígido |
| `messagingaccess` | **Bloquear Acesso a Mensagens** | Impede que aplicativos leiam ou enviem SMS/mensagens. | Extremo, Rígido |
| `notificationaccess` | **Bloquear Acesso a Notificações** | Impede que aplicativos de terceiros leiam suas notificações do sistema. | Extremo, Rígido |
| `emailaccess` | **Bloquear Acesso a E-mail** | Bloqueia o acesso de aplicativos às contas de e-mail configuradas no Windows. | Extremo, Rígido |
| `tasksaccess` | **Bloquear Acesso a Tarefas** | Impede que aplicativos acessem suas listas de tarefas (To Do). | Extremo, Rígido |
| `voiceactivationaccess` | **Bloquear Ativação por Voz** | Desativa a escuta contínua em segundo plano para palavras de ativação por voz. | Extremo, Rígido |
| `phoneaccess` | **Bloquear Acesso a Chamadas Telefônicas** | Impede que aplicativos façam ligações telefônicas pelo dispositivo. | Extremo, Rígido |
| `trustedaccess` | **Bloquear Acesso a Dispositivos Confiáveis** | Impede aplicativos de usarem dispositivos confiáveis pareados sem autorização. | Extremo, Rígido |
| `calendaraccess` | **Bloquear Acesso ao Calendário** | Bloqueia o acesso de aplicativos aos seus eventos e compromissos do Calendário. | Extremo, Rígido |
| `motionaccess` | **Bloquear Acesso a Movimento** | Impede que aplicativos leiam sensores de movimento/acelerômetro. | Extremo, Rígido |
| `radioaccess` | **Bloquear Controle de Rádios** | Impede aplicativos de ligarem ou desligarem rádios sem fio (Bluetooth/Wi-Fi). | Extremo, Rígido |
| `recordingsaccess` | **Bloquear Acesso a Gravações** | Restringe permissões de gravação de áudio/tela por aplicativos. | Extremo, Rígido |
| `screenshotborderaccess` | **Bloquear Acesso a Bordas de Captura** | Impede aplicativos de desabilitarem a borda indicativa ao capturar a tela. | Extremo, Rígido |
| `lockscreencamera` | **Desativar Câmera na Tela de Bloqueio** | Bloqueia a abertura da câmera diretamente a partir da tela de bloqueio do Windows. | Extremo, Rígido |
| `default0user` | **Remover Conta defaultuser0** | Remove a conta temporária residual 'defaultuser0' que às vezes sobra após a instalação inicial (OOBE) do Windows. | Extremo, Rígido |
| `cameraccess` | **Bloquear Acesso à Câmera** | Bloqueia globalmente o acesso à webcam para aplicativos. ATENÇÃO: desative se usar reuniões/chamadas de vídeo no PC. | Extremo |
| `microphoneaccess` | **Bloquear Acesso ao Microfone** | Bloqueia globalmente o acesso ao microfone para aplicativos. ATENÇÃO: desative se usar chamadas de voz, Discord ou reuniões. | Extremo |
| `systemaccess` | **Bloquear Acesso ao Sistema de Arquivos** | Restringe o acesso amplo de aplicativos da Store aos arquivos e pastas do seu disco. | Extremo |
| `notificationtray` | **Desativar Bandeja de Notificações** | Oculta e desabilita a Central de Notificações e avisos pop-up no canto inferior direito da tela. | Extremo |

### Categoria: Telemetria (19 itens)
| ID | Função | O que faz | Perfis |
| :--- | :--- | :--- | :--- |
| `wtelemetry` | **Desativar Telemetria do Windows** | Desativa os serviços e políticas de coleta de dados de diagnóstico (DiagTrack/AllowTelemetry), impedindo o envio de relatórios de uso para a Microsoft. | Básico, Extremo, Pós-Instalação, Rígido |
| `wsearchtelemetry` | **Desativar Telemetria do Windows Search** | Impede que a barra de pesquisa do Windows envie o que você digita para a Microsoft e desativa sugestões/resultados web do Bing no Menu Iniciar. | Básico, Extremo, Pós-Instalação, Rígido |
| `officetelemetry` | **Desativar Telemetria do Office** | Bloqueia a coleta de dados de uso, logs de erro e diagnósticos do pacote Microsoft Office (Word, Excel, PowerPoint, etc.). | Básico, Extremo, Pós-Instalação, Rígido |
| `appexperience` | **Desativar Telemetria de Apps (AppExperience)** | Desabilita tarefas agendadas do 'Application Experience' que coletam e enviam estatísticas de compatibilidade dos programas instalados. | Pós-Instalação |
| `wfeedback` | **Desativar Feedback do Windows** | Define a frequência de solicitações de avaliação/feedback do Windows como 'Nunca', evitando pop-ups perguntando sua opinião. | Básico, Extremo, Pós-Instalação, Rígido |
| `handwriting` | **Desativar Telemetria de Escrita à Mão** | Impede o compartilhamento de dados de escrita manual/caneta e personalização de digitação com a Microsoft. | Extremo, Pós-Instalação, Rígido |
| `windowsdrm` | **Bloquear Acesso Internet do DRM** | Impede que o Windows Media Digital Rights Management (DRM) acesse a internet para validar licenças automaticamente. | Extremo, Pós-Instalação, Rígido |
| `cloudbasedspeech` | **Desativar Reconhecimento de Voz na Nuvem** | Impede o envio de gravações de voz para os servidores de reconhecimento de fala online da Microsoft. | Pós-Instalação |
| `adobetelemetry` | **Bloquear Telemetria Adobe (hosts)** | Adiciona os domínios de telemetria e verificação da Adobe ao arquivo 'hosts' do Windows para bloquear conexões de rastreamento. | Extremo, Pós-Instalação, Rígido |
| `nvidiatelemetry` | **Desativar Telemetria NVIDIA** | Desabilita tarefas agendadas e serviços de telemetria instalados pelo driver da placa de vídeo NVIDIA (NvTmRep). | Básico, Extremo, Pós-Instalação, Rígido |
| `vscodetelemetry` | **Desativar Telemetria Visual Studio / VSCode** | Desativa o envio de diagnósticos e telemetria de uso do Visual Studio e VS Code. | Extremo, Pós-Instalação, Rígido |
| `mediatelemetry` | **Desativar Telemetria do Media Player** | Impede o Windows Media Player de enviar informações sobre mídias reproduzidas. | Extremo, Pós-Instalação, Rígido |
| `powershelltelemetry` | **Desativar Telemetria do PowerShell** | Define a variável de ambiente do sistema 'POWERSHELL_TELEMETRY_OPTOUT = 1' para desativar telemetria do PowerShell 7+. | Extremo, Pós-Instalação, Rígido |
| `ccleanertelemetry` | **Desativar Telemetria do CCleaner** | Desativa tarefas agendadas de telemetria e monitoramento do CCleaner. | Extremo, Pós-Instalação, Rígido |
| `googleupdates` | **Desativar Atualizações em 2º Plano do Google** | Desabilita serviços e tarefas do Google Update que rodam continuamente em segundo plano (você ainda pode atualizar o Chrome manualmente em 'Sobre'). | Extremo, Pós-Instalação |
| `adobeupdates` | **Desativar Atualizações em 2º Plano da Adobe** | Desabilita serviços e tarefas de atualização automática em segundo plano da Adobe. | Extremo, Pós-Instalação |
| `deliveryoptimization` | **Desativar Otimização de Entrega (P2P)** | Impede que o Windows use sua internet para enviar atualizações a outros PCs via P2P (reduz consumo de banda em segundo plano). | Básico, Extremo, Pós-Instalação, Rígido |
| `meteredconnection` | **Desativar Updates em Conexão Limitada** | Impede o download automático de atualizações do Windows quando conectado em redes marcadas como limitadas (ex: 4G/roteador celular). | Extremo, Pós-Instalação, Rígido |
| `driverupdates` | **Desativar Updates Automáticos de Drivers** | Impede que o Windows Update baixe e sobrescreva seus drivers de hardware automaticamente. | Extremo |

### Categoria: Jogos (3 itens)
| ID | Função | O que faz | Perfis |
| :--- | :--- | :--- | :--- |
| `gamemode` | **Desativar Modo de Jogo (Game Mode)** | Desativa o recurso Modo de Jogo do Windows (útil caso cause queda de FPS ou instabilidade em alguns títulos). | Pós-Instalação |
| `gamebar` | **Desativar Xbox Game Bar / DVR** | Desativa a Game Bar e a gravação em segundo plano (GameDVR), reduzindo sobrecarga de GPU/CPU em jogos. | Extremo, Pós-Instalação |
| `mousedelay` | **Remover Atrasos de Menu e Mouse Hover** | Zera os valores de 'MenuShowDelay' e 'MouseHoverTime' para deixar a abertura de menus instantânea e responsiva. | Básico, Extremo, Rígido |

### Categoria: Desempenho (14 itens)
| ID | Função | O que faz | Perfis |
| :--- | :--- | :--- | :--- |
| `backgroundapps` | **Desativar Apps em Segundo Plano** | Impede que aplicativos da Microsoft Store fiquem rodando em segundo plano consumindo CPU, RAM e bateria quando não estão abertos. | Extremo, Pós-Instalação, Rígido |
| `bitlocker` | **Desativar BitLocker** | Desabilita a criptografia automática de dispositivo (PreventDeviceEncryption = 1) e inicia a descriptografia do BitLocker na unidade do sistema (C:). | Desativar BitLocker, Extremo, Pós-Instalação, Rígido |
| `manualservices` | **Definir Serviços Não Essenciais como Manuais** | Altera dezenas de serviços secundários do Windows de Automático para Manual para economizar RAM e CPU. | Básico, Extremo, Pós-Instalação, Rígido |
| `wsearch` | **Desativar Indexação (Windows Search)** | Para e desabilita o serviço de indexação 'WSearch', reduzindo uso constante de disco/SSD. A busca continua funcionando, porém sem índice prévio. | Extremo, Pós-Instalação |
| `hags` | **Desativar Agendamento de GPU (HAGS)** | Desativa o Hardware-Accelerated GPU Scheduling. Pode resolver engasgos/stuttering em placas de vídeo específicas ou gravação de tela. | Extremo |
| `ipv6` | **Priorizar IPv4 sobre IPv6** | Configura o Windows para preferir conexões IPv4 antes de IPv6, evitando lentidão em redes onde o IPv6 do provedor é instável. | Extremo |
| `coreisolation` | **Desativar Isolamento de Núcleo (HVCI)** | Desativa o Memory Integrity (HVCI) para ganhar desempenho em jogos e CPUs antigas. ATENÇÃO: reduz uma camada de proteção de segurança do kernel. | Extremo |
| `disableprefetch` | **Desativar Prefetch / Superfetch** | Desativa o serviço SysMain e o Prefetch de memória. Recomendado para SSDs onde o pré-carregamento não traz ganho real e gera escrita extra. | Extremo |
| `storagesense` | **Desativar Sensor de Armazenamento** | Desativa o Sensor de Armazenamento automático para evitar que o Windows apague arquivos da pasta Downloads ou Lixeira sozinho. | Extremo |
| `cloudflaredns` | **Definir DNS Cloudflare (1.1.1.1 / 1.0.0.1)** | Configura o adaptador de rede ativo para usar os servidores DNS da Cloudflare (1.1.1.1 e 1.0.0.1), priorizando velocidade e privacidade. | Manual |
| `googledns` | **Definir DNS Google (8.8.8.8 / 8.8.4.4)** | Configura o adaptador de rede ativo para usar o Google Public DNS (8.8.8.8 e 8.8.4.4) para resolução rápida e estável. | Manual |
| `quad9dns` | **Definir DNS Quad9 (9.9.9.9 / 149.112.112.112)** | Configura o DNS seguro Quad9 (9.9.9.9), que bloqueia domínios maliciosos e phishing em nível de rede. | Manual |
| `opendns` | **Definir DNS OpenDNS (208.67.222.222 / 208.67.220.220)** | Configura o adaptador de rede ativo para usar os servidores OpenDNS da Cisco (208.67.222.222). | Manual |
| `adguardns` | **Definir DNS AdGuard (94.140.14.14 / 94.140.15.15)** | Configura o AdGuard DNS (94.140.14.14), que bloqueia anúncios e rastreadores diretamente na resolução de DNS. | Manual |

### Categoria: Vários (8 itens)
| ID | Função | O que faz | Perfis |
| :--- | :--- | :--- | :--- |
| `darkmode` | **Ativar Modo Escuro no Windows** | Ativa o tema escuro nativo tanto para os aplicativos quanto para a barra de tarefas e menus do Windows. | Pós-Instalação |
| `recentapps` | **Ocultar Apps Recentes no Menu Iniciar** | Remove a seção 'Adicionados recentemente' do topo do Menu Iniciar. | Pós-Instalação |
| `settingshome` | **Ocultar Página Inicial das Configurações** | Remove a aba inicial 'Home' (com recomendações e propaganda da conta Microsoft) do aplicativo Configurações do Windows 11. | Pós-Instalação |
| `endtask` | **Adicionar 'Finalizar Tarefa' na Barra** | Adiciona a opção 'Finalizar Tarefa' diretamente ao clicar com o botão direito em qualquer ícone da barra de tarefas (Windows 11). | Básico, Extremo, Rígido |
| `filextensions` | **Mostrar Extensões de Arquivos** | Exibe extensões de arquivos conhecidas (.exe, .pdf, .jpg, .txt) no Explorador de Arquivos para maior segurança e controle. | Extremo, Rígido |
| `hiddenfiles` | **Mostrar Arquivos Ocultos** | Exibe pastas e arquivos ocultos (como AppData e ProgramData) no Explorador de Arquivos. | Extremo, Rígido |
| `homegallery` | **Remover Início e Galeria do Explorer** | Remove as seções 'Início' e 'Galeria' do painel esquerdo do Explorador de Arquivos do Windows 11. | Extremo |
| `stickykeys` | **Desativar Teclas de Aderência** | Impede que a janela irritante de 'Teclas de Aderência' apareça quando você pressiona Shift 5 vezes seguidas. | Extremo |

### Debloat de Aplicativos (Seleção Individual)
- **Apps Nativos Microsoft (47)**: 3D Builder (Modelagem 3D) (`Microsoft.3DBuilder`), Visualizador 3D (`Microsoft.Microsoft3DViewer`), App Connector (Legado) (`Microsoft.AppConnector`), Bing Receitas / Food & Drink (`Microsoft.BingFoodAndDrink`), Bing Saúde e Bem-Estar (`Microsoft.BingHealthAndFitness`), Bing Search (Integração de Busca) (`BingSearch`), Bing Tradutor (`Microsoft.BingTranslator`), Bing Viagens (`Microsoft.BingTravel`), Clipchamp (Editor de Vídeo) (`Clipchamp.Clipchamp`), Relógio e Alarmes (`Microsoft.WindowsAlarms`), Hub de Feedback (`Microsoft.WindowsFeedbackHub`), Obter Ajuda (Get Help) (`Microsoft.GetHelp`), Dicas / Primeiros Passos (`Microsoft.Getstarted`), Reprodutor Multimídia / Groove Música (`Microsoft.ZuneMusic`), GroupMe (Mensageiro) (`Microsoft.GroupMe10`), Email e Calendário (Clássico) (`microsoft.windowscommunicationsapps`), Microsoft 365 / Office Hub (`Microsoft.MicrosoftOfficeHub`), Microsoft Family Safety (`MicrosoftCorporationII.MicrosoftFamily`), Microsoft Lens (Scanner) (`Microsoft.Office.Lens`), Gravador de Som (`Microsoft.WindowsSoundRecorder`), Microsoft Notícias (`Microsoft.News`), Pessoas / Contatos (`Microsoft.People`), Paciência (Solitaire Collection) (`Microsoft.MicrosoftSolitaireCollection`), Microsoft Teams (Pessoal) (`MSTeams`), Microsoft To Do (Tarefas) (`Microsoft.Todos`), Carteira Microsoft (`Microsoft.Wallet`), Microsoft Whiteboard (`Microsoft.Whiteboard`), Minecraft (Versão UWP) (`Microsoft.MinecraftUWP`), Portal de Realidade Mista (VR) (`Microsoft.MixedReality.Portal`), Bing Finanças / Dinheiro (`Microsoft.BingFinance`), Bing Notícias (`Microsoft.BingNews`), Bing Esportes (`Microsoft.BingSports`), Clima (MSN Tempo) (`Microsoft.BingWeather`), OneNote para Windows 10 (`Microsoft.Office.OneNote`), Novo Outlook para Windows (`Microsoft.OutlookForWindows`), Planos de Celular (OneConnect) (`Microsoft.OneConnect`), Paint 3D / Paint UWP (`Microsoft.MSPaint`), Telefone (CommsPhone) (`Microsoft.CommsPhone`), Vincular ao Celular (Phone Link) (`Microsoft.YourPhone`), Print 3D (`Microsoft.Print3D`), Assistência Rápida (Suporte Remoto) (`QuickAssist`), Skype (`Microsoft.SkypeApp`), Notas Autoadesivas (Sticky Notes) (`Microsoft.MicrosoftStickyNotes`), Microsoft Sway (`Microsoft.Office.Sway`), Programa de Melhoria de Experiência (`UserExperienceImprovementProgram`), Mapas do Windows (`Microsoft.WindowsMaps`), Complemento Microsoft Phone (`Microsoft.WindowsPhone`).

- **Apps de Terceiros / OEM (27)**: ACG Media Player (Reprodutor) (`ACGMediaPlayer`), Actipro Software (Bloat OEM) (`ActiproSoftwareLLC`), Adobe Photoshop Express (`AdobePhotoshopExpress`), Bubble Witch 3 Saga (Jogo) (`BubbleWitch3Saga`), Candy Crush Saga / Soda (Jogo) (`CandyCrush`), Dropbox (Promo OEM) (`DropboxOEM`), Duolingo (Idiomas) (`Duolingo-LearnLanguagesforFree`), Eclipse Manager (Bloat OEM) (`EclipseManager`), Facebook App (`Facebook`), Flipboard (Notícias) (`Flipboard`), Hidden City (Jogo) (`HiddenCity`), Hulu (Streaming) (`Hulu`), iHeartRadio (Rádio) (`ClearChannelRadioDigital.iHeartRadio`), LinkedIn para Windows (`LinkedInForWindows`), McAfee Security / Promo OEM (`McAfee`), Netflix App (`Netflix`), OneCalendar (`OneCalendar`), Pandora Music (`PandoraMediaInc`), Random Salad Games (Jogos) (`RandomSaladGamesLLC`), Royal Revolt 2 (Jogo) (`Royal Revolt`), Shazam (`ShazamEntertainmentLtd.Shazam`), Speed Test (Teste de Velocidade) (`Speed Test`), Spotify (App da Store) (`SpotifyAB.SpotifyMusic`), Sway (Terceiros/Store) (`Sway`), X / Twitter App (`Twitter`), Viber (Mensageiro) (`Viber`), Wunderlist (Tarefas) (`Wunderlist`).

---

## 4. Aba **Interface** (10 ajustes reversíveis)
Todos os itens abaixo leem o estado atual do Registro e permitem alternar entre **Ativo** e **Padrão** com 1 clique:

| ID | Recurso | O que faz | Estados |
| :--- | :--- | :--- | :--- |
| `darkmode` | **Modo Escuro (Apps e Sistema)** | Alterna entre o tema escuro e o tema claro para aplicativos e barra de tarefas. | `Escuro` / `Claro` |
| `classicmenu` | **Menu de Contexto Clássico (Windows 10)** | No Windows 11, alterna entre o menu completo clássico e o menu moderno reduzido. | `Clássico (Win10)` / `Padrão (Win11)` |
| `photoviewer` | **Visualizador de Fotos Clássico** | Habilita o Visualizador de Fotos clássico do Windows na lista 'Abrir com' (via PhotoViewer.dll). | `Ativo` / `Padrão` |
| `filextensions` | **Mostrar Extensões de Arquivos** | Exibe extensões conhecidas (.exe, .pdf, .jpg, .txt) no Explorador de Arquivos. | `Visíveis` / `Ocultas` |
| `endtask` | **Botão 'Finalizar Tarefa' na Barra** | Adiciona 'Finalizar Tarefa' ao clicar com o botão direito em apps na barra de tarefas. | `Ativo` / `Padrão` |
| `hiddenfiles` | **Mostrar Arquivos e Pastas Ocultas** | Exibe arquivos e pastas ocultas (como AppData e ProgramData) no Explorer. | `Visíveis` / `Ocultos` |
| `taskbarleft` | **Barra de Tarefas à Esquerda (Win11)** | Alinha os ícones da barra de tarefas à esquerda (estilo Windows 10) ou ao centro. | `Esquerda` / `Centro` |
| `recentapps` | **Ocultar Apps Recentes no Iniciar** | Remove a seção 'Adicionados recentemente' no Menu Iniciar. | `Ocultos` / `Visíveis` |
| `settingshome` | **Ocultar Página Inicial das Configurações** | Remove a aba 'Início' (com recomendações) das Configurações do Windows 11. | `Oculta` / `Visível` |
| `homegallery` | **Remover Início e Galeria do Explorer** | Oculta Início e Galeria do painel esquerdo e abre direto em 'Este Computador'. | `Removidos` / `Padrão` |

---

## 5. Aba **Sistema**
Painel de controle direto (lê o estado atual do Windows e aplica/reverte imediatamente):

1. **Plano de Energia**: alterna entre *Equilibrado (Balanced)*, *Alto Desempenho* e *Desempenho Máximo (Ultimate)* via `powercfg`.
2. **Política do Windows Update**: alterna entre *Padrão do Windows*, *Apenas Segurança* (adiamento de recursos) e *Desativar Updates*, além de atalhos para *Verificar Atualizações* e *Liberar Pausa de 20 Anos*.
3. **Windows Defender**: exibe status de Proteção em Tempo Real, Tamper Protection e limite de CPU; permite alternar *Tempo Real* (quando Tamper Protection não bloquear), *Limitar CPU (25% / 50%)*, iniciar *Varredura Rápida* e abrir a *Segurança do Windows*.
4. **Hibernação, Fast Startup e Restauração**: alterna Hibernação (`powercfg -h`), Inicialização Rápida (`HiberbootEnabled`) e cria Ponto de Restauração com 1 clique.

---

## 6. Aba **Hardware** (Diagnóstico + Tempo Real + Sensores + Estresse)
1. **CPU**: Uso atual (%), clock médio (MHz), temperatura, VCore e potência em tempo real, além de modelo, fabricante, arquitetura, socket, núcleos, threads e caches L2/L3.
2. **Placa-Mãe**: Modelo do sistema, fabricante/modelo/série da placa-mãe, fabricante, versão e data da BIOS.
3. **Memória**: Uso em tempo real (Total, Em Uso GB/%, Disponível GB) e seletor individual por pente/slot comparando **Clock Configurado Real** vs. **Clock Nominal do Pente**, tensão, tipo DDR, fabricante, Part Number e Serial.
4. **GPU**: Uso (%), temperatura, clock e VRAM utilizada em tempo real, além de modelo, VRAM total, driver, resolução e taxa de atualização (Hz).
5. **Discos**: Tipo de mídia (`SSD`/`HDD`), barramento (`NVMe`/`SATA`/`USB`), capacidade, versão do Firmware, Serial, saúde (`HealthStatus`/`OperationalStatus`), temperatura, desgaste S.M.A.R.T. (%) e horas ligado.
6. **Sensores & Estresse**:
   - Leitura em tempo real (a cada 1s) de temperatura CPU/GPU/Discos, pico máximo térmico, uso de CPU (%), VCore, potência (W), clock médio e RPM de ventoinhas via `LibreHardwareMonitorLib.dll` (carregada de `libs\` localmente ou em memória no modo remoto com limpeza imediata do temporário).
   - Teste de Estresse de CPU com modos **Multi-Thread (100%)**, **Multi-Thread (50%)** e **Single-Thread (1 Thread)**, cronômetro e trava térmica seletiva (`92 °C`) marcada por padrão.
   - Botão **Exportar Relatório (.txt)** com ficha completa do hardware da máquina.
