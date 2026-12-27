# Living Survivors AI (Fork) — Project Zomboid Build 42

Mod Lua enxuto integrado ao **LivingSurvivorsAI-Bridge** (Node.js), sem arquivos legados ou campanhas fixas.

- **ID do Mod:** `LivingSurvivorsAI_Fork`
- **Versão alvo:** Project Zomboid Build 42

---

## Funcionalidades

1. **Tecla `F8` — Spawnar NPC ao Lado:**
   - Exibe a lista de NPCs sincronizados pelo servidor (`living_npc_roster.json`) e permite escolher qual NPC spawnar (ou trazer) exatamente ao lado do jogador.
2. **Botão direito no NPC → `Inspecionar NPC`:**
   - Exibe os status de **Confiança**, **Amizade** e **Romance** (oculto se `age < 18`) com os rótulos oficiais enviados pelo Bridge.
   - Switch **Seguir** (`Seguindo` / `Aguardando`).
   - Switch **Imortalidade** (imortal e ignorado por zumbis).
3. **Escuta contínua do microfone (VAD 3s):**
   - Enquanto você está em partida perto de um NPC spawnado, o Bridge mantém o microfone em escuta contínua.
   - Ao falar e ficar **3 segundos em silêncio**, o áudio é transcrito e enviado à LLM configurada no servidor para o NPC responder por voz (TTS) e texto acima da cabeça, atualizando Confiança, Amizade e Romance ao vivo.

---

## Estrutura (`42/media/lua/`)
- `shared/LivingJSON.lua`: parser/serializador JSON puro em Lua.
- `shared/LivingRoster.lua`: leitura e normalização de `living_npc_roster.json`.
- `shared/LivingSurvivorData.lua`: estado e persistência no `ModData`.
- `client/LivingWorldNPC.lua`: spawn ao lado do jogador, aparência humana, seguir e imortalidade.
- `client/LivingContextMenu.lua`: opção `Inspecionar NPC` no botão direito.
- `client/LivingNpcDetailsUI.lua`: janela `Inspecionar NPC`.
- `client/LivingTeleportUI.lua`: seletor de spawn na tecla `F8`.
- `client/LivingBridgeClient.lua`: heartbeat contínuo com o NPC mais próximo e recepção das respostas da LLM.
- `client/LivingClientMain.lua`: entrypoint do client.
