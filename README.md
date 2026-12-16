# App de Fotos (`camerashot`)

Aplicativo **Flutter** de cabine fotográfica em modo totem (paisagem, tela cheia imersiva) desenvolvido para robôs **OrionStar / Buddy**, integrado a um ecossistema **PHP** composto por **Central de Licenças (RSA-2048)**, **Painel Web com Editor Visual de Layout**, **Galeria** e **Captura de Leads via QR Code**.

---

## Arquitetura Geral

O sistema é dividido em três camadas integradas:

1. **App Mobile / Totem (Flutter + Dart — `lib/`)**
   - Fluxo completo de autoatendimento em tela cheia imersiva (`SystemUiMode.immersive`, orientação paisagem).
   - Engine de layout dinâmico proporcional (`ElementoTela` / `BotaoTela`): fundos, botões, molduras, vídeo de processamento, cor primária, PIN e timers são atualizados via sincronização remota com fallback automático para os assets embutidos no APK.
   - Composição de imagem em **isolate dedicado** (`compute`), garantindo resolução mínima Full HD (`1920x1080`) com sobreposição de moldura PNG e preservação de proporção.
   - **Fila resiliente de uploads em disco** (`FilaEnvios`): persiste cada foto composta antes do envio HTTP multipart, realiza retentativas automáticas a cada 20 s, sobrevive a quedas de rede/reinicializações e permite continuar atendendo a fila de pessoas mesmo em conexões instáveis.
2. **Integração Nativa Android (`android/.../MainActivity.kt`)**
   - Canal nativo `MethodChannel('appfotos/robo')` conectado ao SDK **OrionStar (`RobotApi`)**.
   - Controle de inclinação vertical da cabeça do robô em **4 estágios** (`50°`, `63°`, `77°`, `90°`), com persistência em `SharedPreferences` e restauração automática ao retomar controle do robô.
   - Leitura do serial de fábrica (`RobotSettings.getSystemSn()` / `SystemProperties`) e modelo (`Build.MODEL`) para vínculo de licença.
   - Controle automático de áudio: silencia `STREAM_MUSIC` enquanto o app está em primeiro plano para suprimir anúncios de fundo do sistema do robô e restaura o estado ao sair.
3. **Backend Web & Licenciamento (PHP — `clientes/` e `servidor/appsBuddy/appFoto/`)**
   - **Central de Licenças (`licencas/`)**: emissão, renovação e desvinculação de códigos `FM-XXXX-XXXX` assinados com **RSA-2048** (`api/ativar.php`). O app valida a assinatura localmente com `pointycastle`, operando offline até o prazo `valido_ate` e bloqueando imediatamente em recusas definitivas (`suspensa`, `expirada`, `desvinculado`).
   - **Painel Web (`painel/`)**: editor visual de posicionamento de botões/elementos (`editor.js`), gestão de eventos ativos (`api/evento.php`), sincronização incremental de mídias (`api/sync.php`), galeria com download em ZIP (`fotos.php`, `fotos_zip.php`), lixeira (`lixeira.php`), área restrita de equipe (`equipe.php`) e página de QR Code com formulário de leads (`qr.php`, `leads.php`, `leads_baixar.php`).

---

## Fluxo da Aplicação

```text
[TelaLicenca] ──(código FM-XXXX-XXXX + token RSA-2048 válido)──► [TelaSemEvento] (se não houver evento aberto)
                                                                       │
                                                       (evento ativo no painel)
                                                                       ▼
[Tela1: Início] ──► [Termos] ──► [Tela2: Câmera + Molduras + Cabeça] ──► [Tela3: Revisão]
      ▲                                                                          │
      │ (5 toques no canto superior direito + PIN)                               ▼
 [AdminScreen]                                                      [Animacao: Composição + FilaEnvios]
                                                                                 │
                                                                       (upload confirmado)
                                                                                 ▼
                                                                    [Tela4: Foto + QR Code]
```

### Painel Administrativo Embarcado (`lib/admin.dart`)
Acessível via gesto oculto (5 toques no canto superior direito + teclado numérico próprio em `lib/pin_admin.dart`):
- Sincronização manual com resumo legível das alterações recebidas do painel.
- Diagnóstico de conectividade em tempo real (acesso à internet + resposta do endpoint `uploadImage.php`).
- Controle manual de inclinação da cabeça do robô.
- Monitoramento e reenvio manual da fila de fotos pendentes (`FilaEnvios`).
- Status de licença, validade, serial do robô, evento ativo, contagem de fotos/falhas do dia, troca ou desvinculação de licença e pré-visualização das telas/molduras instaladas.

---

## Estrutura do Projeto

```text
.
├── lib/
│   ├── main.dart               # Bootstrap, carregamento de serviços e modo imersivo
│   ├── app_config.dart         # Configuração remota, sync incremental, layout proporcional e cache de mídia
│   ├── licenca.dart            # Ativação, renovação periódica e verificação RSA-2048 (pointycastle)
│   ├── tela_licenca.dart       # Interface de ativação/troca de licença com teclado customizado
│   ├── evento.dart             # Polling do evento ativo e destino autorizado de upload
│   ├── tela_sem_evento.dart    # Bloqueio automático quando não há evento aberto no painel
│   ├── tela1.dart              # Tela inicial, timer de inatividade e gatilho do admin
│   ├── termos.dart             # Aceite de termos e tela de confirmação de recusa
│   ├── tela2.dart              # Preview espelhado da câmera, seletor de molduras e captura
│   ├── tela3.dart              # Revisão da foto com moldura
│   ├── animacao.dart           # Vídeo de carregamento + composição em isolate (Full HD)
│   ├── fila_envios.dart        # Fila persistente em disco com upload multipart e retry
│   ├── tela4.dart              # Exibição da foto final, QR Code e popup de inatividade
│   ├── admin.dart              # Painel administrativo embarcado no robô
│   ├── pin_admin.dart          # Diálogo de PIN com teclado responsivo em onPointerDown
│   ├── controle_cabeca.dart    # Slider/diálogo para inclinação da cabeça via MethodChannel
│   ├── elementos_tela.dart     # Widgets ElementoTela e BotaoTela (layout por frações de tela)
│   └── robo_info.dart          # Leitura de serial de fábrica e modelo via MethodChannel
├── android/
│   └── app/src/main/kotlin/com/bynexti/camerashot/MainActivity.kt
├── test/                       # Testes unitários e de widget (licença, evento, fila, cabeça, compartilhamento)
├── clientes/                   # Estrutura do painel web PHP, central de licenças, login e APIs
├── servidor/appsBuddy/appFoto/ # Estrutura de deploy do servidor PHP (painel, galeria, leads e APIs)
└── assets/                     # Imagens, moldura padrão e vídeos de fallback embutidos no APK
```

---

## Stack & Dependências Principais

- **Flutter / Dart** (SDK `^3.8.0-91.0.dev`)
- **Câmera & Mídia:** `camera`, `image`, `video_player`, `outlined_text`
- **Rede & Segurança:** `http`, `http_parser`, `pointycastle` (verificação RSA-2048 / SHA-256)
- **QR Code & Sistema:** `qr_flutter`, `path_provider`, `package_info_plus`, `permission_handler`, `android_intent_plus`, `url_launcher`
- **Nativo Android:** Kotlin + OrionStar `RobotApi` (`libs/*.jar`)
- **Backend Web:** PHP (sem frameworks pesados, armazenamento em JSON/arquivos e proteção via `.htaccess`)

---

## Como Executar e Testar

### 1. Pré-requisitos
- Flutter SDK instalado e configurado
- Android SDK / JDK 11+ (para build Android)
- PHP 7.4+ / 8.x (para rodar o painel web e as APIs)

### 2. Instalar dependências e rodar os testes
```bash
flutter pub get
flutter test
```

### 3. Gerar o APK
```bash
flutter build apk --release
```

Para apontar o build para outra instância da Central de Licenças:
```bash
flutter build apk --release --dart-define=CENTRAL_LICENCAS=https://seu-dominio.com/licencas/
```

---

## Configuração do Servidor PHP (Arquivos Locais)

Por segurança, todos os arquivos `*.local.php` (chaves privadas e senhas) estão listados no `.gitignore` e **não são versionados**. Ao configurar o backend em um servidor PHP, crie os arquivos locais correspondentes com suas próprias credenciais:

- **`licencas/config/licencas.local.php`**
  ```php
  <?php
  return array(
      'usuario' => 'admin',
      'senha' => '<DEFINA_UMA_SENHA_FORTE>',
      'dias_offline' => 7,
      'dias_carencia' => 7,
      'chave_privada' => "-----BEGIN PRIVATE KEY-----\n...\n-----END PRIVATE KEY-----\n",
  );
  ```
- **`config/painel.local.php`**
  ```php
  <?php
  return array(
      'usuario' => 'cliente',
      'senha' => '<SENHA_DO_PAINEL>',
      'usuario_equipe' => 'equipe',
      'senha_equipe' => '<SENHA_DA_EQUIPE>',
      'nome' => 'App de Fotos',
      'pasta_fotos' => '',
      'limite_gb' => 5,
      'exigir_licenca' => true,
      'login_unico' => '',
  );
  ```
- **`config/galeria.local.php`** *(quando a galeria legada estiver habilitada)*
  ```php
  <?php
  return array(
      'senha' => '<SENHA_DA_GALERIA>',
  );
  ```

> Caso gere um novo par de chaves RSA-2048 para a Central de Licenças, atualize também a chave pública correspondente em `lib/licenca.dart` e `painel/licenca.php` antes de compilar um novo APK.

