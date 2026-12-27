# Living Survivors AI (Fork) — Project Zomboid Build 42

Fork local do mod **Living Survivors AI** integrado ao **LivingSurvivorsAI-Bridge** (Node.js) com roster dinâmico de NPCs, sistema de 3 status independentes, rádio dinâmico e teleporte rápido (`F8`).

- **ID do Mod:** `LivingSurvivorsAI_Fork`
- **Versão alvo:** Project Zomboid Build 42
- **Bridge Server:** https://github.com/SaluRamos/LivingSurvivorsAiBridge-Fork

## Principais Recursos
- **Roster Dinâmico (`living_npc_roster.json`):** spawna exclusivamente os NPCs criados no painel do Bridge nas coordenadas reais `(x, y, z)`. Campanha fixa legada (Clarice / `102.2 MHz`) desativada (`CUSTOM_ROSTER_MODE = true`).
- **Rádio Dinâmico:** cada NPC recebe uma frequência própria (`100.1 MHz`, `100.3 MHz`, ...).
- **3 Status Independentes + Deltas:**
  - `trust` (`0.00–1.00`, 20 níveis) — corte `>= 0.55` para atender chamados e ordens.
  - `friendship` (`0.00–1.00`, 20 níveis).
  - `romance` (`0.00–1.00`, 10 níveis) — travado em `0.00` para `age < 18`.
- **Teleporte Rápido (`F8`):** integrado diretamente via `LivingTeleportUI.lua` (não requer addon separado).

## Instalação
1. Coloque esta pasta em `C:\Users\SaluC\Zomboid\mods\LivingSurvivorsAI-Fork\`.
2. Inicie o **LivingSurvivorsAI-Bridge** (`iniciar_servidor.bat`) para sincronizar `living_npc_roster.json`.
3. No Project Zomboid Build 42, desative o mod original da Workshop e ative **Living Survivors AI (Fork)**.

## Estrutura Lua (Build 42)
```text
42/media/lua/
  shared/   # LivingRoster, LivingSurvivorData, LivingQuestState, LivingJSON, ...
  client/   # LivingClientMain, LivingBridgeClient, LivingWorldNPC, LivingDialogueUI, LivingRadioClient, LivingTeleportUI, ...
  server/   # LivingEmergencyRadio (desativado em CUSTOM_ROSTER_MODE)
```

## Licença
Fork local para desenvolvimento e estudo. A pasta original da Workshop nunca deve ser modificada.
