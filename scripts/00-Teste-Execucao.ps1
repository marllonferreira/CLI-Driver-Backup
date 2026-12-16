
# Titulo: Teste de Execução
# Desc: Script simples para verificar se o CLI-Master-Win consegue localizar e executar perfis PowerShell externos.

Add-Type -AssemblyName System.Windows.Forms

[System.Windows.Forms.MessageBox]::Show(
    "OK! O script externo foi executado com sucesso.",
    "CLI-Master-Win - Teste",
    [System.Windows.Forms.MessageBoxButtons]::OK,
    [System.Windows.Forms.MessageBoxIcon]::Information
)
