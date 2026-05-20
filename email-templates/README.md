# Templates de email para Supabase Auth (self-hosted)

Estos templates HTML reemplazan los defaults en inglés de GoTrue por versiones
en español, acogedoras y con la imagen de marca de Mi Campo.

## Archivos

| Archivo | Cuándo se envía | Subject |
|---|---|---|
| `confirmation.html` | Cuando se invita a alguien NUEVO (`signInWithOtp` + `shouldCreateUser:true`) | 🌱 Te han invitado a Mi Campo |
| `magic_link.html` | Cuando alguien YA registrado pide entrar | 🔓 Tu enlace de acceso a Mi Campo |

## Cómo aplicar (3 opciones)

### Opción A — Supabase Studio (más fácil si lo tienes)
1. Abre `https://api.micampoconia.com/studio` (o el subdominio del Studio).
2. **Authentication → Email Templates**.
3. Para cada uno: pega el contenido del archivo correspondiente y guarda el subject.

### Opción B — Variables de entorno del contenedor `auth`
SSH al servidor donde corre Supabase y edita el `docker-compose.yml` (o `.env`) del servicio `auth`:

```yaml
auth:
  environment:
    GOTRUE_MAILER_SUBJECTS_CONFIRMATION: "🌱 Te han invitado a Mi Campo"
    GOTRUE_MAILER_SUBJECTS_MAGIC_LINK:   "🔓 Tu enlace de acceso a Mi Campo"
    GOTRUE_MAILER_TEMPLATES_CONFIRMATION: "https://www.micampoconia.com/email-templates/confirmation.html"
    GOTRUE_MAILER_TEMPLATES_MAGIC_LINK:   "https://www.micampoconia.com/email-templates/magic_link.html"
```

(Subir los HTMLs al bucket S3 + CloudFront primero — los puedes meter en `s3://micampoconia-frontend/email-templates/`.)

Reiniciar: `docker compose restart auth`.

### Opción C — Management API (si está expuesta)
```bash
curl -X PATCH "https://api.micampoconia.com/v1/projects/<ref>/config/auth" \
  -H "Authorization: Bearer <PAT>" \
  -H "Content-Type: application/json; charset=utf-8" \
  --data-binary @config.json
```

Donde `config.json`:
```json
{
  "mailer_subjects_confirmation": "🌱 Te han invitado a Mi Campo",
  "mailer_subjects_magic_link":   "🔓 Tu enlace de acceso a Mi Campo",
  "mailer_templates_confirmation_content": "<contenido HTML del confirmation.html escapado>",
  "mailer_templates_magic_link_content":   "<contenido HTML del magic_link.html escapado>"
}
```

## Variables Go template disponibles
- `{{ .ConfirmationURL }}` — enlace que crea la sesión
- `{{ .Token }}` — código de 6 dígitos
- `{{ .Email }}` — email del destinatario
- `{{ .SiteURL }}` — URL del sitio (https://www.micampoconia.com)
- `{{ .Data.invited_by }}` — nombre de quien invita (lo pasamos en `signInWithOtp` → `options.data`)
- `{{ .Data.invited_name }}` — nombre del invitado
- `{{ .Data.invited_role }}` — rol (`jornalero`, `proveedor`, `almacén`)

## Importante: anti-spam
Aunque actualices el template, los correos pueden seguir cayendo en spam si:
- Falta DKIM en DNS (✅ ya añadido a Route53 — propaga en 5-30 min).
- El dominio es nuevo y Gmail no tiene reputación todavía (pídele al primer destinatario que marque "No es spam").
- El rate-limit de GoTrue está al máximo (`GOTRUE_RATE_LIMIT_EMAIL_SENT=100` recomendado).
