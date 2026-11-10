# MX Click Switch

Protótipo para três Macs com um mouse em cada máquina e um MX Mechanical pareado por Bluetooth nos canais 1, 2 e 3. Um clique físico solicita que o Mac atualmente conectado ao teclado o envie ao canal do Mac que recebeu o clique.

**Estado em 29/10/2026:** funcionamento confirmado pelo usuário no ambiente de três Macs. Após autorizar Monitoramento de Entrada, o diagnóstico identificou o teclado `MX MCHNCL`, com três canais e suporte a `ChangeHost` (índice `0x09`). O usuário confirmou a troca manual do canal 1 para o 2 e, depois, a troca automática pelo clique. A execução em Intel e o início automático por LaunchAgent ainda não foram confirmados. O código foi compilado para Intel e Apple Silicon, com alvo macOS 13 ou posterior.

## Caminho principal: instalador e app da barra de menus

### 1. Gerar o instalador (uma vez, em um Mac)

Requer as ferramentas de linha de comando da Apple (`xcode-select --install`). Na pasta do projeto:

```bash
./Criar-instalador.command
```

Se o macOS disser "permissão negada" depois de um clone ou `git pull`, rode uma vez `bash Criar-instalador.command`. Ele corrige o bit executável dos scripts do repositório e segue a geração do instalador.

Isso gera `dist/Instalar MX Click Switch.pkg` e `dist/MX-Click-Switch-1.1.dmg`. O `.dmg` contém o instalador, o desinstalador e instruções curtas. Copie o `.dmg` para os outros dois Macs.

### 2. Instalar em cada Mac

1. Abra o `.dmg` e depois **Instalar MX Click Switch.pkg**. O app vai para `/Applications`.
2. O ícone de teclado aparece na barra de menus e o assistente abre sozinho.
3. **Primeiro Mac:** siga os passos (permissão, teclado, canal, endereços dos três Macs). O segredo compartilhado é gerado automaticamente. No passo Segredo, clique em **Copiar código**.
4. **Outros Macs:** no primeiro passo do assistente, cole o código e clique em **Usar este código**. Depois dê a permissão e escolha o canal deste Mac.
5. Em Ajustes do Sistema > Privacidade e Segurança > Monitoramento de Entrada, ligue **MX Click Switch** e também **MXClickSwitch**, se aparecer. O assistente tem botões para pedir a permissão e abrir os Ajustes.
6. Termine em **modo simulação**. No menu, use **Testar troca** com o teclado conectado ao Mac. Quando confirmar, desligue **Modo simulação** no menu.

O menu mostra se o teclado está neste Mac, se o agente está ativo e o último evento. Ele também tem liga/desliga da troca automática, **Abrir log**, **Copiar código para os outros Macs**, **Abrir ao iniciar sessão** e **Desinstalar**. O agente que troca o teclado é um LaunchAgent da sua sessão: inicia sozinho ao entrar e continua funcionando mesmo com o ícone fechado.

Configuração, log e estado ficam em `~/Library/Application Support/MXClickSwitch/` (`config.json`, `agent.log`, `status.json`). Uma instalação anterior feita pelo `Instalar.command` usa a mesma pasta. Ao abrir o novo app, o LaunchAgent passa a apontar para `/Applications`.

### Gatekeeper, quarentena e assinatura

O app e o instalador usam assinatura **ad-hoc** (`codesign -s -`), sem Developer ID nem notarização. No Mac onde você gerou o instalador, nada fica em quarentena. Nos outros Macs, um arquivo recebido por AirDrop, e-mail ou download ganha o atributo de quarentena, e o macOS pode bloquear o `.pkg`. Nesse caso, abra **Ajustes do Sistema > Privacidade e Segurança**, role até o aviso sobre o instalador e clique em **Abrir Mesmo Assim**. Em versões antigas do macOS, também funciona clicar com o botão direito no `.pkg` e escolher **Abrir**. Também é possível remover a quarentena no Terminal:

```bash
xattr -dr com.apple.quarantine ~/Downloads/MX-Click-Switch-1.1.dmg
```

Cada nova compilação muda a assinatura ad-hoc. Depois de atualizar, pode ser preciso desligar e ligar de novo o Monitoramento de Entrada do app.

### Atualizar

Baixe o `.dmg` novo e rode **Instalar MX Click Switch.pkg** por cima da instalação existente. O identificador do pacote (`local.mxclickswitch.pkg`) é fixo, então o macOS trata como upgrade: o app em `/Applications` é substituído, o agente é recarregado e a configuração é mantida (`~/Library/Application Support/MXClickSwitch/`, incluindo `config.json`, o segredo compartilhado, `status.json` e o log).

No menu do ícone há **Procurar atualizações…** e a opção de verificar automaticamente uma vez por dia. O repositório [alebialowas/mx-click-switch](https://github.com/alebialowas/mx-click-switch) é privado: sem um token, a API pública do GitHub não lista as releases, então esse item abre a [página de versões](https://github.com/alebialowas/mx-click-switch/releases) no navegador. Se o repositório ficar público, o app passa a comparar a versão instalada com as releases (incluindo pré-releases), avisar quando houver uma mais nova e oferecer o download do `.pkg` para `~/Downloads` e a abertura no Instalador do macOS. Não há instalação silenciosa.

A assinatura deste app é **ad-hoc**. Depois de cada atualização o macOS pode pedir de novo o Monitoramento de Entrada, porque a assinatura muda. Só um certificado Developer ID (com notarização) evita isso.

### Remover

Pelo menu do ícone, **Desinstalar…**. Ou rode **Desinstalar MX Click Switch.command**, que está no `.dmg`: ele para o agente, remove o início automático, apaga o app de `/Applications` (pede a senha de administrador) e pergunta se deve apagar configuração e logs.

## Fluxo antigo pelos scripts (continua funcionando)

Os scripts `.command` abaixo continuam disponíveis para diagnóstico e para quem preferir o Terminal. Eles usam o `MX Click Switch.app` gerado nesta pasta pelo `build.command`.

## Primeiro, confirme a troca no teclado

1. Extraia a pasta completa para um local estável. Evite executar dentro do ZIP.
2. Deixe o teclado conectado a este Mac e execute **Diagnostico.command**.
3. Em Ajustes do Sistema → Privacidade e Segurança → Monitoramento de Entrada, autorize `MX Click Switch.app` e o executável `mxswitch` que fica em `MX Click Switch.app/Contents/Resources/`. O diagnóstico mostra os caminhos. No seletor de arquivos, use Command+Shift+G para colá-los. Se o Terminal aparecer como responsável pela execução, autorize-o também.
4. Feche e execute o diagnóstico novamente. Ele deve mostrar `ChangeHost` e o canal atual. Uma permissão negada e um teclado incompatível podem produzir o mesmo erro; não presuma compatibilidade até esta consulta funcionar.
5. Execute **Testar-troca.command** e informe outro canal já pareado, com o Mac de destino acordado. Confirme que consegue digitar nele. As teclas físicas de canal do teclado permitem voltar.

Se o diagnóstico continuar sem identificar `ChangeHost` após a permissão e com o teclado acordado/conectado, pare aqui: esta versão ainda não resolve a troca no seu teclado. Guarde a saída do diagnóstico para investigação. Não é necessário instalar o restante para fazer este teste.

## Configure os três Macs

Copie **a mesma pasta deste pacote** para os três Macs. O `config.json` contém um segredo compartilhado, que deve ser igual nas três cópias. Não publique esse arquivo.

Execute **Configurar.command** em cada Mac e informe:

- O canal Bluetooth deste Mac no teclado: 1, 2 ou 3. Cada Mac usa um canal diferente.
- Os três endereços na ordem dos canais. Use IPv4 Tailscale (`100.x.x.x`) ou nomes MagicDNS completos que resolvam para IPv4. Também é possível usar IPv4 da rede doméstica.

Use os mesmos três endereços e a mesma ordem nas três configurações. Escolha um caminho de rede; não é necessário configurar Tailscale e LAN ao mesmo tempo. Este programa usa IPv4.

O Tailscale deve estar conectado, com as regras da tailnet permitindo UDP entre os três Macs na porta **45873**. Na LAN, o firewall também precisa permitir essa porta entre eles. Se o macOS pedir acesso à rede local ou conexões de entrada, permita para este aplicativo. Não é preciso encaminhar portas no roteador.

Os relógios dos Macs precisam estar sincronizados automaticamente: mensagens com mais de dois segundos de diferença são descartadas. Os três Macs devem estar acordados, com sessão iniciada, e o Bluetooth deve estar ligado.

## Valide os cliques sem trocar o teclado

Execute **Simular.command** nos três Macs e mantenha as janelas abertas. Clique no mouse de um Mac diferente daquele que está conectado ao teclado. Na janela do Mac conectado ao teclado, deve aparecer:

`SIMULAÇÃO: teclado local iria para o canal 2.`

O canal exibido deve ser o do Mac em que você clicou. Repita para os três destinos, mudando manualmente o teclado quando necessário. Os cliques continuam funcionando normalmente. Ctrl+C encerra cada simulação.

## Ative a troca automática agora

Após configurar os três Macs e liberar as permissões, execute **Ativar-agora.command** em cada um. Ele ativa a troca real: clique no mouse de outro Mac, aguarde a reconexão Bluetooth e digite no destino. Deixe o Tailscale conectado quando utilizar seus endereços.

Mantenha as três janelas do Terminal abertas. **Ctrl+C** encerra o agente daquele Mac. Esse foi o modo usado no teste de funcionamento confirmado pelo usuário. Não execute junto com uma simulação ou com a versão instalada pelo LaunchAgent.

## Ative ao iniciar a sessão

Encerre as simulações e as janelas de **Ativar-agora.command** com Ctrl+C antes de instalar, para liberar a porta. Execute **Instalar.command** em cada Mac. Digite `REAL` quando solicitado somente depois de confirmar a troca manual e a simulação. Enter instala em modo de simulação.

O instalador copia o app para `~/Library/Application Support/MXClickSwitch/` e registra um LaunchAgent da sua sessão. Como o caminho muda, o macOS pode pedir novamente Monitoramento de Entrada para o app e o `mxswitch` instalados. Autorize os dois nesse caminho e execute o instalador novamente. Também permita acesso à rede local, se solicitado. Não utiliza sudo.

Os logs ficam em `~/Library/Application Support/MXClickSwitch/agent.log`. Uma mensagem `command sent` confirma envio ao teclado; confirme a conexão digitando no Mac de destino.

Cada etapa do caminho de troca aparece no log (ou na janela do Ativar-agora): `Clique local: pedido ... enviado`, no Mac que clicou; `Pedido do canal N recebido; teclado neste Mac: ...`, no Mac conectado; e, do `mxswitch`, as coleções HID candidatas, o índice de dispositivo/relatório/feature do ChangeHost, os bytes `HID++ write ... IOReturn=0x00000000` e `command sent`. Mensagens `Pacote UDP rejeitado`, `teclado não está neste Mac`, `open failed ... (Input Monitoring?)` ou `troca NÃO enviada` indicam em qual etapa a troca parou. O agente aceita os nomes `keyboardName`, `MX MCHNCL` e `MX Mechanical`.

Depois de instalado, editar a configuração da pasta original não altera a cópia instalada: execute o instalador novamente para aplicar. Ele sempre pergunta o modo. Não deixe uma simulação da pasta original e a versão instalada rodando juntas no mesmo Mac.

**Parar.command** encerra a versão instalada até o próximo login. **Desinstalar.command** remove o início automático e preserva o aplicativo, a configuração e os logs. Para remover tudo, após desinstalar apague a pasta `MXClickSwitch` de Application Support.

## Comportamento e limites

- Captura somente cliques; não captura teclas ou texto, nem envia coordenadas ou conteúdo da tela. Os pacotes contêm canal, horário e identificador aleatório, autenticados com HMAC-SHA256.
- O teclado recebe o comando do Mac ao qual está conectado. O destino não tenta tomar a conexão Bluetooth diretamente.
- O programa filtra o nome `MX MCHNCL`, observado neste Mac. Se outro Mac expuser um nome diferente, ajuste `keyboardName` no `config.json` dele. O diagnóstico também consulta `MX Mechanical`.
- Atende ao teclado conectado diretamente por Bluetooth. Este pacote não foi preparado para receptores Bolt.
- Cliques repetidos em menos de 300 ms são agrupados. A latência inclui a comunicação entre Macs e a reconexão Bluetooth; não há garantia de troca instantânea. Após clicar, aguarde a conexão antes de digitar.
- Não encaminha as teclas digitadas durante a troca. Teclas mantidas pressionadas durante uma troca podem ter comportamento inesperado.
- Se a rede estiver indisponível, o Mac de origem dormir ou a sessão estiver bloqueada, use as teclas físicas de canal. O agente funciona dentro da sessão do usuário; a tela de login e o desbloqueio inicial do FileVault não estão cobertos.
- Não há confirmação automática de chegada ao destino. Se o teclado não mudar, outro clique solicita nova tentativa. Cliques quase simultâneos em Macs diferentes podem causar uma troca transitória antes de atender ao pedido mais recente.
- Não há rotação automática de logs nesta versão. Podem ser apagados com o programa parado.

## Código e validação

`MXClickSwitch.swift` implementa o detector de clique, comunicação UDP, autenticação e acionamento da ferramenta HID++. `third_party/mxswitch.c` vem do projeto [mxswitch](https://github.com/marcocosta97/mxswitch), sob licença MIT, com uma alteração para filtrar os dispositivos antes de abri-los. A origem e o hash do código baixado estão em `third_party/ORIGEM.txt`.

`build.command` recompila com as ferramentas de linha de comando da Apple, sem bibliotecas adicionais, e assina localmente. O app não tem assinatura Developer ID nem notarização; caso o macOS bloqueie um pacote transferido, revise o código e use a opção de abrir permitida pelos Ajustes ou recompile localmente. Recompilar pode exigir autorizar Monitoramento de Entrada novamente.

Testes disponíveis, sem trocar o teclado:

```bash
"MX Click Switch.app/Contents/MacOS/MXClickSwitch" --self-test
"MX Click Switch.app/Contents/MacOS/MXClickSwitch" --network-self-test
```

O primeiro verifica autenticação e rejeição de mensagens inválidas ou expiradas. O segundo envia e recebe um aviso autenticado pela interface de loopback. Esses testes não validam a rede entre os três Macs, o detector de cliques real nem a troca Bluetooth: os passos de diagnóstico, simulação e teste manual acima cobrem essas etapas.
