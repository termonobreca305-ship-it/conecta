# Changelog ORBILINK Mobile

## 0.5.8+13
- O perfil mostra o número ORBILINK; contas sem número escolhem a província para o obter.

## 0.5.7+12
- Porta predefinida 8100 (API móvel do ORBILINK).

## 0.5.6+11 — Sincronização Mob ↔ Core
- Adicionado snapshot autenticado de sincronização entre o Android e o Core central.
- Adicionado envio de lotes de operações com identificadores idempotentes.
- Adicionada fila local persistente para mensagens e aprovação de contactos offline.
- Adicionado cache local do último snapshot confirmado.
- Sincronização automática no arranque, a cada 30 segundos, ao regressar ao primeiro plano e após eventos WebSocket.
- O estado móvel passou a ser guardado no ficheiro central `orbilink.db`.
- Migração automática e não destrutiva dos registos da antiga `mobile_users.db`.
- Mantidos WebRTC, sinalização WebSocket, fallback HTTP e módulos Dual Vision existentes.

## 0.5.5+10 — Sinalização em tempo real
- WebSocket autenticado e eventos de chamadas.
- Configuração centralizada STUN/TURN e fallback HTTP.
