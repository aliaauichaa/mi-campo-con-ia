# Mi Campo con IA

Smart agriculture management web app (**PWA**) for farms — centralises field data, IoT sensor readings and **AI-assisted recommendations**.

**Live:** https://www.micampoconia.com  
**Instagram:** [@micampoconia](https://www.instagram.com/micampoconia/) — 1,500+ followers

## What it does

Mi Campo con IA helps small farms manage plots, expenses, sales, workdays, irrigation, stock and team messaging from a single installable web app. It centralises readings from field IoT sensors and offers recommendations through a generative-AI assistant.

## Architecture

- **Frontend** — installable single-page **PWA** hosted on **Amazon S3 + CloudFront**.
- **Backend** — **Supabase** (PostgreSQL, Auth, Edge Functions, Storage), self-hosted on **AWS Lightsail**.
- **Security** — PostgreSQL **Row-Level Security (RLS)** so every user only accesses their own data.
- **AI** — generative-AI assistant powered by **Claude (Anthropic)** through an AWS Lambda proxy.
- **Email** — branded transactional emails via **Amazon SES** (SPF / DKIM / DMARC configured).

## Contents of this repository

| Path | Description |
|---|---|
| `supabase/rls-policies.sql` | PostgreSQL Row-Level Security policies and helper functions. Each user sees only their own records; an admin role sees everything. Idempotent script. |
| `supabase/functions/invite-user/` | Supabase Edge Function (Deno / TypeScript) that invites or re-invites users by email. |
| `supabase/cors-config.json` | CORS configuration. |
| `email-templates/` | Branded HTML transactional email templates — sign-up, magic link, password recovery and invitation. |

Secrets are read from **environment variables** — none are stored in the code.

## Tech stack

Supabase (PostgreSQL, Auth, Edge Functions) · Deno / TypeScript · AWS (Lightsail, S3, CloudFront, Lambda, SES) · Anthropic Claude API · PWA

## Note

This repository contains the **backend and security layer**, published as a portfolio sample. The application is in active pilot use with real users; infrastructure identifiers and the single-page frontend are not included.

---

Developed by **Ali Aauicha** — [linkedin.com/in/ali-aauicha](https://linkedin.com/in/ali-aauicha/)
