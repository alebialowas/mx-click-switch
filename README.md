# MX Click Switch

Transfere um teclado Logitech MX Mechanical para o Mac cujo mouse recebeu um clique. Um agente roda em cada um dos três Macs e envia pedidos de troca autenticados pela rede doméstica ou Tailscale.

**Funcionamento confirmado em 29/10/2026:** o usuário validou a troca Bluetooth e a troca automática pelo clique no mouse em seu ambiente de três Macs, após liberar Monitoramento de Entrada. Os testes locais de autenticação e UDP também passaram. A validação se aplica ao ambiente testado; a execução em Intel e o início automático por LaunchAgent ainda não foram confirmados. Veja [VALIDACAO.txt](VALIDACAO.txt).

## Instalar (caminho principal)

Em um Mac com as ferramentas de linha de comando da Apple, rode `./Criar-instalador.command`. Ele gera `dist/Instalar MX Click Switch.pkg` e um `.dmg` para levar aos outros Macs. Se o macOS disser "permissão negada" depois de um clone ou `git pull`, rode uma vez `bash Criar-instalador.command`: ele corrige o bit executável dos scripts e segue a geração do instalador. O instalador coloca o app em `/Applications`. O app fica na barra de menus e tem assistente de configuração, permissões, Testar troca, liga/desliga, log, início no login, checagem de atualizações e desinstalação. Para atualizar, baixe o `.dmg` novo e rode o instalador por cima: a configuração em `~/Library/Application Support/MXClickSwitch/` é mantida. Com a assinatura ad-hoc, o macOS pode pedir de novo o Monitoramento de Entrada depois de cada atualização, porque a assinatura muda; só um certificado Developer ID resolve. O repositório no GitHub é privado, então o item **Procurar atualizações…** abre a página de versões no navegador (a consulta automática à API não funciona sem token). Passo a passo e notas sobre Gatekeeper em [LEIA-ME.md](LEIA-ME.md).

## Começar pelo código-fonte

Requer macOS 13+ e as ferramentas de linha de comando da Apple (`xcode-select --install`, se necessário).

1. Clone ou baixe este repositório.
2. Execute `./build.command` para gerar o aplicativo localmente.
3. Execute `./Preparar-config.command` **uma única vez** para gerar seu segredo compartilhado.
4. Copie a pasta com o aplicativo e o mesmo `config.json` para os três Macs. O arquivo real é ignorado pelo Git; mantenha-o privado.
5. Siga o [guia de diagnóstico, configuração e instalação](LEIA-ME.md). Cada cópia usa o canal local correspondente ao Mac.

O repositório contém somente o código-fonte, scripts, documentação e uma configuração de exemplo. O aplicativo compilado e os segredos locais não são versionados. Não gere segredos diferentes nos três Macs.

## Ativar sem instalar

Depois de configurar os canais e validar a troca Bluetooth, execute `Ativar-agora.command` nos três Macs. Ele ativa a troca real e mantém o agente rodando enquanto a janela do Terminal estiver aberta. Ctrl+C encerra. Autorize Monitoramento de Entrada e acesso à rede quando o macOS solicitar. Não execute junto com a versão instalada pelo LaunchAgent.

## Arquivos principais

- `MXClickSwitch.swift`: agente com detector de cliques, comunicação UDP e acionamento da troca.
- `App/`: app da barra de menus em SwiftUI (`MenuApp.swift`), assistente (`SetupView.swift`) e lógica sem interface (`Core.swift`).
- `Criar-instalador.command` e `installer/`: geração do `.pkg` e do `.dmg`, scripts do instalador e desinstalador.
- `third_party/mxswitch.c`: ferramenta HID++, com licença e procedência na mesma pasta.
- `build.command`: compilação para Intel e Apple Silicon e assinatura local.
- `Diagnostico.command`, `Simular.command` e `Testar-troca.command`: validação em etapas.
- `Instalar.command` e `Desinstalar.command`: início automático na sessão do usuário e remoção.
