# Publicar uma nova versão do Truefinder

Os apps instalados procuram atualização ao abrir e a cada hora. Quando uma versão nova é publicada, aparece o aviso **"Uma nova versão do Truefinder está disponível"** com o botão **Instalar e reiniciar**. Quem marcar "Instalar atualizações automaticamente" recebe a versão sem precisar clicar.

- Atualização: [Sparkle](https://sparkle-project.org)
- Site: https://truefinder.app
- Versões e `appcast.xml`: https://github.com/lrebitte/Truefinder-releases
- Assinatura: certificado **Developer ID Application** da conta Apple **CARRO APP**

## Configuração (uma vez só)

### 1. Adicionar a conta CARRO APP no Xcode
Xcode → Settings → **Accounts** → **+** → Apple Account → entre com o Apple ID da conta do time.

Só isso: o script usa essa conta para assinar com **Developer ID** (assinatura gerenciada pela Apple, sem precisar criar certificado) e para enviar à **notarização**. A conta precisa ter o papel **Account Holder** ou **Admin** no time da CARRO APP.

### 2. (Opcional) Certificado local e notarytool
Se preferir não depender do Xcode logado: crie o certificado em Xcode → Settings → Accounts → Manage Certificates → **+** → Developer ID Application, e guarde um perfil de notarização com:
```bash
xcrun notarytool store-credentials truefinder-notary --apple-id SEU_APPLE_ID --team-id TEAM_ID
```
O script detecta e usa esses dois automaticamente.

### 3. Team ID
Detectado sozinho pelo time "CARRO APP" da conta no Xcode. Para fixar, preencha `TEAM_ID` em `Config/release.env`.

### 4. Backup da chave do Sparkle (importante)
As atualizações são assinadas com uma chave guardada no Keychain deste Mac (conta `truefinder`). **Se ela se perder, os apps instalados param de aceitar atualizações.** Faça um backup e guarde em local seguro, por exemplo um cofre de senhas:
```bash
build/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys --account truefinder -x ~/Desktop/truefinder-sparkle-key.txt
```
Para usar em outro Mac: `generate_keys --account truefinder -f arquivo.txt`.

## Publicar uma versão
```bash
./scripts/release.sh 1.0.1 "Visualizador de vídeos mais rápido
Correção na pesquisa por extensão"
```
Cada linha das notas vira um item da lista no aviso de atualização. O script:
1. compila em Release;
2. assina com o Developer ID;
3. notariza na Apple (alguns minutos);
4. gera o `.zip` e o `appcast.xml` assinados;
5. publica no GitHub Releases.

## Instalar em outro Mac
Baixe o **`Truefinder-x.y.z.dmg`** em https://github.com/lrebitte/Truefinder-releases/releases/latest, abra e arraste o **Truefinder** para **Aplicativos**.

- Na primeira abertura, o assistente "Permissões do Truefinder" pede tudo de uma vez só. Como todas as versões são assinadas pela mesma conta (CARRO APP), as permissões ficam guardadas nas atualizações.
- Se a pessoa abrir o app direto do .dmg ou de Downloads, ele oferece se mover para Aplicativos e ejeta o .dmg.
- Depois disso, ele se atualiza sozinho.

Para gerar só o .dmg (ex.: teste): `scripts/make-dmg.sh <Truefinder.app> <saída.dmg>`
