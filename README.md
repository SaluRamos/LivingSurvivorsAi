# Living Survivors AI (Fork) — Project Zomboid Build 42

Fork local minimalista do mod **Living Survivors AI**, integrado ao **LivingSurvivorsAI-Bridge** (Node.js).

- **ID do Mod:** `LivingSurvivorsAI_Fork`
- **Versão alvo:** Project Zomboid Build 42
- **Bridge Server:** https://github.com/SaluRamos/LivingSurvivorsAiBridge-Fork

---

## Funcionalidades Ativas Atualmente (Core Minimalista)

Por enquanto, **apenas** estas 5 funcionalidades estão ativas para reconstruirmos o restante em cima de **telemetria 3D 100% em texto** (sem captura de tela):

1. **Instanciar NPCs no mundo:** lê `living_npc_roster.json` e spawna os personagens nas coordenadas reais `(x, y, z)`.
2. **Conversar:** diálogo presencial (texto e voz via IPC com o Bridge Server, tecla `K` ou menu de contexto → *Conversar*).
3. **Seguir jogador:** ordem `Seguindo` (menu de contexto → *Seguir (Me Siga)*).
4. **Esperar no local:** ordem `Aguardando` (menu de contexto → *Esperar no Local*).
5. **Invencibilidade:** alternância por NPC (menu de contexto → *Invencibilidade: LIGADA / DESLIGADA*).

---

## Funcionalidades Removidas / Desativadas (Roadmap para Reconstrução com Telemetria em Texto)

Todo o código original continua preservado no histórico do Git (`origin/main`), mas os recursos abaixo foram **desativados no entrypoint (`LivingClientMain.lua`) e no menu de contexto** para limpar o client antes da reescrita baseada em telemetria textual:

- **Campanha fixa legada:** Clarice, Frank, Daniel, Hannah, Marcus Vance, O Comandante, casa em Irvington, cena dos pais no Aeroporto de Louisville, carta de despedida e Ato III.
- **Rádio e Walkie-Talkie:** `LivingRadioClient.lua`, `LivingEmergencyRadio.lua` (`102.2 MHz`), sintonização de presets, menu de contexto em rádios do inventário/mundo e chamadas proativas.
- **Inventário / Mochila / Comércio:** `LivingInventoryUI.lua`, entrega/troca de itens, botão de abrir mochila no inventário e menu de itens.
- **Necessidades físicas e cuidados:** fome, sede, fadiga, cura/curativos, dar comida/água, tratamento médico da Hannah e munição do Frank.
- **Ordens táticas avançadas:** combate/ataque (`Combate`), esconder (`Escondida`), agachar/furtivo (`Furtivo`), silêncio (`Silencio`), vasculhar suprimentos (`Vasculhar`), vigiar porta e patrulhar.
- **Veículos:** entrar/sair de carros (`NoCarro`, `enterVehicle`, `exitVehicle`) e menu de contexto em veículos.
- **Psicologia avançada:** `LivingPsychology.lua` (estresse, moral, medo, teimosia, discordância/recusa autônoma).
- **Decisões e dilemas morais:** `LivingDecisions.lua` e `LivingDecisionsUI.lua`.
- **Interações sociais espontâneas NPC↔NPC:** `LivingSocialSystem.lua` e `LivingSocialManager.lua`.
- **Audição 3D e comentários ambientais automáticos:** reação a tiros, batidas em portas, sirenes e tempestades.
- **Menu/suporte a atores legados do Project A-Life.**
- **Teleporte rápido (`F8`):** `LivingTeleportUI.lua` (mantido no repositório, mas não carregado no modo minimalista atual).
- **Captura de tela (`screen-vision.js`):** removida definitivamente do Bridge Server.

---

## Instalação
1. Coloque esta pasta em `C:\Users\SaluC\Zomboid\mods\LivingSurvivorsAI-Fork\`.
2. Inicie o **LivingSurvivorsAI-Bridge** (`iniciar_servidor.bat`) para gerar `living_npc_roster.json`.
3. No Project Zomboid Build 42, desative o mod original da Workshop e ative **Living Survivors AI (Fork)**.

## Licença
Fork local para desenvolvimento e estudo. A pasta original da Workshop nunca deve ser modificada.
