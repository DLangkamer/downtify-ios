# Downtify iOS (community client, extra features)

A native SwiftUI iOS client for the self-hosted [Downtify](https://github.com/henriquesebastiao/downtify) server (mobile API v1).
GPL-3.0. Inspired by the Aura music client and the official Android client
[downtify-android](https://github.com/henriquesebastiao/downtify-android) (both GPL-3.0).

I built this before finding [michaelmoskie/Downtify-IOS-Client](https://github.com/michaelmoskie/Downtify-IOS-Client),
which is more mature (tests, SQLite, localization, TestFlight). This repository is published so that
**the features below can be read, reused and ported** into that project. See [FEATURES.md](FEATURES.md)
for where each one lives in the code and which server routes it uses.

Status: built for iOS 16+, tested only in the iOS Simulator and sideloaded builds. It has no automated tests.

---

# Versão em português

# Downtify iOS

App nativo (SwiftUI) para iPhone/iPad que conversa com o seu servidor **Downtify** self-hosted
via API mobile v1 (`docs/mobile-client-contract.md` do repositório do servidor).

## O que já faz (versão 0.1)
- Conectar ao servidor (endereço) e entrar com usuário/senha **ou** código de pareamento (`XXXX-XXXX` ou link `downtify://pair?...`)
- Sincronizar a biblioteca (incremental, com cursor) e atualizar em tempo real via WebSocket
- Músicas / álbuns / artistas / playlists / curtidas
- Streaming com AVPlayer: original no Wi-Fi, MP3/AAC em dados móveis; Opus/OGG convertidos automaticamente em MP3
- Controles na tela de bloqueio e Central de Controle, fila, aleatório, "tocar a seguir"
- Downloads offline em segundo plano (por faixa, álbum, artista ou playlist)
- Buscar no catálogo do servidor, colar link (faixa/álbum/playlist), pedir download e acompanhar a fila em tempo real
- Relato de reproduções ao servidor (`/api/discover/listens`)

## Compilar
Precisa de um Mac com Xcode 16+ **ou** do GitHub Actions (workflow já incluso).

### Testar no simulador do iPhone (Mac)
```bash
./scripts/run-simulator.sh
```
Compila, abre o Simulator e inicia o app. Precisa de Xcode instalado (o XcodeGen é instalado sozinho pelo Homebrew).

### Gerar o .ipa no Mac
```bash
brew install xcodegen
./scripts/build-ipa.sh          # gera build/Downtify.ipa (sem assinatura)
# ou para abrir no Xcode:
xcodegen generate && open Downtify.xcodeproj
```

### No GitHub (sem Mac)
1. Suba esta pasta para um repositório seu (privado serve).
2. Aba **Actions → Build IPA → Run workflow**.
3. Baixe o artefato `Downtify-ipa` (contém `Downtify.ipa`).

## Instalar no iPhone (sideload)
Instale **SideStore** ou **AltStore** no iPhone, abra o `.ipa` com ele e use seu Apple ID.
Com Apple ID gratuito o app expira em 7 dias (o SideStore/AltStore renova sozinho).

## Estrutura
- `project.yml` – definição do projeto (XcodeGen gera o `.xcodeproj`)
- `Downtify/Core` – cliente da API, WebSocket, player, downloads, estado do app
- `Downtify/Views` – telas SwiftUI

## Novidades da v0.4

- **Letras**: painel do player com páginas *Capa / Letra / Fila*. Letra sincronizada (LRC) com linha atual em destaque, rolagem automática e toque para pular; cai para letra simples se não houver sincronizada.
- **Normalização de volume** (Ajustes → Reprodução), usando o perfil de loudness do servidor (só reduz volume, o iOS não amplifica).
- **Playlists editáveis**: criar (+ na Biblioteca → Playlists), renomear, excluir, adicionar faixas (segurar uma música → *Adicionar à playlist…* ou botão no player) e remover (deslizar).
- **Pareamento por QR code** (câmera; no simulador cole o código/link).
- **CarPlay**: abas Início, Playlists, Biblioteca (álbuns/artistas/todas) e Curtidas, tela *Tocando agora* com botão *A seguir*.

### CarPlay – como testar e limitações

- No **simulador**, o app já sobe com a permissão de CarPlay (`Config/Downtify.entitlements`, aplicada só em builds de simulador). Com o simulador do iPhone em foco, abra o menu **I/O → External Displays → CarPlay** (no Xcode atual o equivalente fica no Device Hub) e abra o app Downtify na tela do carro.
- Em **aparelho real** o CarPlay exige o entitlement `com.apple.developer.carplay-audio`, que a **Apple concede por solicitação** a contas de desenvolvedor pagas. Com instalação por SideStore/AltStore (Apple ID gratuito) o ícone não aparece no carro. O resto do app funciona normalmente.

## Novidades da v0.5

- **Descobrir** (nova aba): artistas, álbuns e playlists sugeridos a partir da sua biblioteca e do que você ouve (`/api/discover`), "Músicas parecidas" (`/api/similar/tracks`), prévia de qualquer música antes de baixar e "Baixar tudo".
- **Cabeçalho estilo Spotify** em álbum, artista, playlist e curtidas: capa grande, nome, detalhes, botão Tocar e degradê com a cor da capa.
- **Player** com fundo na cor da capa, botão de músicas parecidas, timer de dormir e AirPlay.
- **Podcasts** (ouvir, baixar episódios no servidor, retomar de onde parou). Assinar um podcast novo exige conta de administrador no servidor.
- **Editar informações** (tags) de uma música, **reordenar** playlists, playlists de outras pessoas separadas, qualidade de streaming no Wi-Fi, **apoiar o artista** (links de compra), descoberta automática de servidores na rede (Bonjour).

## Novidades da v0.6

- **Monitor** (Descobrir → Monitor): lista playlists e artistas acompanhados pelo servidor, com última verificação, intervalo, pausar/retomar, "verificar agora", tipos de lançamento e excluir. Botão **Seguir** nas telas de artista.
- **Paradas de sucesso** (Descobrir): músicas, álbuns, artistas e playlists mais ouvidos (Deezer), com prévia de 30 s.
- **Recursos de conta** (Ajustes → Conta): o servidor só deixa criar/alterar monitores e assinar podcasts a quem entra com login (o token do app tem permissão limitada). Ativando, o app guarda usuário/senha no Keychain e usa uma sessão separada só para isso.

## Novidades da v0.7

- **Offline automático** (Ajustes → Offline): mantém curtidas e playlists escolhidas sempre baixadas, com limite de espaço e opção "só no Wi-Fi". Também no menu "…" de cada playlist.
- **Siri e Atalhos**: "Tocar minhas curtidas no Downtify", "Tocar aleatório…", "Tocar playlist X…", "Continuar ouvindo…".
- **Playlists inteligentes** na Início (Mais tocadas, Redescubra, Nunca ouvidas, Novas da semana/mês) e **ordenar/filtrar por década** na Biblioteca.
- **O que falta** (Descobrir → Monitor): lançamentos dos artistas monitorados que ainda não estão na biblioteca, com "Verificar todos" e "Baixar tudo que falta".

## v0.8
- Animação de abertura: tela de lançamento preta + logo (sem flash branco) seguida de splash animada.
