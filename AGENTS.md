# LivingSurvivorsAI (Fork) — Regras do Mod Lua (Build 42)

## 0. Glossário & Nomenclatura Oficial
- **`bridge` / `server`:** servidor Node.js que roda LLM, TTS, gerencia `characters` e é a **única** fonte dos **enums** (`TrustEnum`, `FriendshipEnum`, `RomanceEnum`).
- **`mod`:** client Lua que roda dentro do jogo Project Zomboid Build 42, comunica com o `bridge` via IPC e instancia o `character` dentro do jogo (puxa status/rótulos do `bridge`, sem duplicar enums).
- **`character`:** NPC.
- **`status`:** atributos do `character` (ex.: confiança, amizade, romance, vida máxima, níveis de habilidades, etc.), exibidos na tela de detalhes do `character` (`LivingNpcDetailsUI.lua`).
- **`PZ` / `B42`:** Project Zomboid / Build 42.
- **`LLM`:** modelo de linguagem que gera respostas, fichas e deltas (`gemini`, `groq`, `ollama`, `lmstudio`, `openai`).
- **`TTS`:** motor de síntese de voz (`kokoro`, `chatterbox-turbo`, `qwen3-tts`, `gemini`, `sapi`).
- **`STT`:** transcrição de voz do jogador para texto.
- **`PTT`:** *Push-to-Talk* — segurar `V` para gravar áudio e soltar para enviar ao `character`.
- **`IPC`:** troca de arquivos JSON entre `bridge` e `mod` (`living_*.json`).
- **`roster`:** lista oficial de `characters` ativos (`living_npc_roster.json`, vinda de `resources/generated-survivors.json`).
- **`preset` (de voz):** arquivo `.wav` de referência usado para definir o timbre do `character` (54 arquivos em `chatterbox-tts/voices/`).
- **`delta`:** variação de um `status` por turno retornada pela `LLM` (`trustDelta`, `friendshipDelta`, `romanceDelta`, em `[-0.10, +0.10]`).
- **`enum`:** níveis nomeados e imutáveis dos `status` (existem **apenas** no `bridge`).
- **`ModData`:** armazenamento nativo do save do `PZ` usado pelo `mod` em Lua.
- **`Workshop`:** pasta original do mod na Steam (**somente leitura**, nunca editar).
- **`fallback`:** alternativa automática acionada quando o motor/provedor principal falha. Neste projeto, **fallback silencioso entre provedores `LLM` ou `TTS` é proibido** em modo estrito — falhas devem ser retornadas e logadas explicitamente.

---

## 1. Repositórios Relacionados
- **Este repo (Mod Client/Server Lua):** `C:\Users\SaluC\Zomboid\mods\LivingSurvivorsAI-Fork` (`https://github.com/SaluRamos/LivingSurvivorsAi.git`)
- **Bridge Server (Node.js):** `C:\Users\SaluC\Zomboid\LivingSurvivorsAI-Bridge` (`https://github.com/SaluRamos/LivingSurvivorsAiBridge-Fork.git`)
- **Pasta ativa carregada pelo PZ Build 42:** `42/media/lua/` (ID do mod: `LivingSurvivorsAI_Fork`).
- **Regra absoluta:** nunca modificar a pasta original da Workshop (`G:\Steam\steamapps\workshop\content\108600\3856520832\mods\LivingSurvivorsAI`).

---

## 2. Arquitetura Modular (`42/media/lua/`)
- **`shared/`** (client + server):
  - `LivingRoster.lua`: fonte única de verdade de NPCs no Lua. Lê `living_npc_roster.json`, normaliza `trust`/`friendship`/`romance` (`if num > 2 then num = num / 100 end`), trava `romance = 0` para `age < 18` e atribui frequência dinâmica (`100.1`, `100.3`, ...).
  - `LivingSurvivorData.lua`: resolve sobreviventes **exclusivamente** via `LivingRoster`.
  - `LivingQuestState.lua`: mantém `CUSTOM_ROSTER_MODE = true`, canais dinâmicos e persistência no `ModData` (`savedTrustScore`, `savedFriendshipScore`, `savedRomanceScore`).
  - `LivingJSON.lua`, `LivingPsychology.lua`, `LivingSocialSystem.lua`, `LivingDecisions.lua`, `LivingI18n.lua`.
- **`client/`**:
  - `LivingClientMain.lua`: entrypoint (`Events.OnGameStart`), inicializa `LivingRoster` e `LivingTeleportUI`.
  - `LivingBridgeClient.lua`: cliente IPC — escreve `living_heartbeat.json` (~1s), `living_ai_request.json` e `living_voice_cmd.json`; lê `living_ai_response.json` e aplica deltas via `applyStatusDeltasToSurvivor()`.
  - `LivingWorldNPC.lua`: spawn físico 3D (`tryAutoSpawnCompanions`), aparência dinâmica, movimento, combate, audição 3D e `moveCharacterInstant()`.
  - `LivingDialogueUI.lua`: UI de diálogo, aplica `trustDelta`/`friendshipDelta`/`romanceDelta` ao vivo e respeita corte `trust >= 0.55`.
  - `LivingRadioClient.lua`: resolve frequências dinamicamente via `LivingRoster.getNpcByFrequency()`.
  - `LivingTeleportUI.lua`: teleporte rápido integrado na tecla **`F8`**.
  - `LivingContextMenu.lua`, `LivingDecisionsUI.lua`, `LivingInventoryUI.lua`, `LivingSocialManager.lua`.
- **`server/`**:
  - `LivingEmergencyRadio.lua`: estação fixa `102.2 MHz` desativada quando `CUSTOM_ROSTER_MODE = true`.

---

## 3. Regras de Negócio Obrigatórias
- **Sem campanha fixa:** não reativar Clarice/Frank/Daniel/Hannah/Marcus/Comandante nem a estação fixa `102.2 MHz`.
- **Relacionamentos (3 status independentes):**
  - `trust` (`0.00–1.00`): corte obrigatório `>= 0.55` para atender chamados e obedecer ordens.
  - `friendship` (`0.00–1.00`): independente de `trust`.
  - `romance` (`0.00–1.00`): travado e oculto em `0.00` para `age < 18`.
  - **Normalização legado:** usar **sempre** `if num > 2 then num = num / 100 end` (nunca `> 1`, senão `1.05` vira `0.01`).
- **Privacidade:** nunca enviar capturas de tela; a percepção enviada ao Bridge deve ser **somente telemetria 3D em texto**.

---

## 4. Protocolo IPC
Canais monitorados: `Zomboid/mod_storage/livingsurvivorsai/`, `Zomboid/mod_storage/livingsurvivorsai_dev/` e `Zomboid/Lua/`.
- **Bridge → Jogo:** `living_npc_roster.json`, `living_ai_response.json`
- **Jogo → Bridge:** `living_heartbeat.json`, `living_ai_request.json`, `living_voice_cmd.json`

---

## 5. Validação
- No Windows, `luac` pode não estar instalado — validar carregamento e ausência de erros de sintaxe/runtime diretamente no `console.txt` ao iniciar o Project Zomboid Build 42.
- Ao alterar regras de IPC ou status, manter compatibilidade com o `LivingSurvivorsAI-Bridge` (`npm test`).
