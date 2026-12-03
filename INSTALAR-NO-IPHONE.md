# Instalar o Downtify no iPhone (grátis) — passo a passo

Cada pessoa (Lorena e esposa) faz o processo no PRÓPRIO iPhone com o PRÓPRIO Apple ID.

## A. No Mac — gerar o arquivo Downtify.ipa
1. Terminal: `brew install xcodegen` (só na primeira vez)
2. `cd ~/Downloads/DOWN/downtify-ios`
3. `./scripts/build-ipa.sh`
4. Resultado: `build/Downtify.ipa`. Mande esse arquivo para o iCloud Drive (pasta Arquivos) para o iPhone enxergar.

## B. No iPhone — preparação
1. App Store: instale o **LocalDevVPN** (necessário para o SideStore instalar/renovar apps).
2. Ajustes → Privacidade e Segurança → **Modo Desenvolvedor** → ligar → reiniciar → confirmar.

## C. No Mac — instalar o SideStore no iPhone (uma única vez)
1. Instale o **iloader** (iloader.app) e, no Mac, nada mais é preciso além do Finder/iTunes.
2. Conecte o iPhone por cabo, toque em "Confiar".
3. No iloader: entre com o Apple ID (do dono do iPhone) → escolha **SideStore** → Install.
   Ele também coloca o "pairing file" automaticamente.
4. No iPhone: Ajustes → Geral → VPN e Gerenciamento de Dispositivo → confie no seu Apple ID.

## D. No iPhone — instalar o Downtify
1. Abra o LocalDevVPN → **Connect** (deixe ligado).
2. Abra o SideStore → aba **My Apps** → botão **+** → escolha `Downtify.ipa` em Arquivos.
3. Aguarde instalar. Abra o Downtify.

## E. Primeiro uso
- Servidor: https://your-downtify-server.example (a esposa entra com o usuário Downtify dela).

## Rotina semanal
O app expira em **7 dias**: abra LocalDevVPN (Connect) → SideStore → My Apps → toque no contador de dias para renovar.

## Limites da conta gratuita
- 7 dias de validade, no máximo 3 apps ativos por Apple ID.
- **CarPlay não funciona** (precisa de conta paga + permissão da Apple).
