# Contrato para o programador da plataforma ORBILINK

A especificação atual da integração móvel está em:

`docs/CONTRATO_API_MOVEL_FASE_2.md`

A APP ORBILINK Mobile 0.3 utiliza exclusivamente a API autenticada `/mobile/v1/*`.

**A plataforma ORBILINK v0.4 entregue para análise ainda não implementa esta API móvel.** O programador deve criar a camada autenticada e ligar os endpoints aos motores existentes, respeitando isolamento por utilizador, autorização por dispositivo, TLS e revogação de tokens.

Não expor as rotas internas `/api/*` do painel diretamente à Internet e não considerar `X-ORBILINK` como autenticação.
