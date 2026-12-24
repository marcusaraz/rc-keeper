# rc-keeper

[English](README.md) · Türkçe

Mac yeniden başladığında ya da Claude Desktop kapanıp açıldığında, Claude Code sohbetlerini
kendiliğinden yeniden açıp **Remote Control** üzerinden başka cihazlardan (telefondaki Claude
uygulaması ya da başka bir bilgisayardaki Claude) ulaşılabilir tutan küçük bir macOS aracı.

## Nasıl çalışır

- Bir LaunchAgent, oturum açılınca `rc-keeper run` döngüsünü başlatır ve dakikada bir tarama yapar.
- Claude Code'un canlı süreç kaydını (`~/.claude/sessions/*.json`) okur. Desktop'ta ya da
  terminalde açık olan sohbetleri öğrenir.
- Bir sohbet, **uygulaması kapandığı için** (Desktop'tan çıkıldı, güncellendi ya da Mac yeniden
  başladı) kapandıysa, onu ayrı bir tmux oturumunda kendi klasöründe yeniden açar:
  `claude --resume <id> --remote-control "<başlık>" --no-chrome`.
  Sohbete mesaj gönderilmez, oturum beklemede açılır.
- Sohbeti uygulamanın içinden kendin kapattıysan (uygulama açıkken) onu geri açmaz.
- **Çakışma:** Araçtaki bir sohbet Desktop'ta ya da terminalde açılırsa, araç kendi kopyasını
  kapatır. Desktop her zaman önceliklidir.
- Düşen oturumu yeniden açar. İlk düşüşte hemen, üst üste düşüşlerde artan aralıklarla
  (en fazla 30 dakika).
- Açılışta bir soru ekranında takılan oturumu öldürmez, `needs input` olarak gösterir.

## Menü çubuğu uygulaması

`RC Keeper.app` menü çubuğunda (saatin yanında) bir anten simgesi gösterir. Simgenin yanında
`!` ile bir sayı varsa o kadar sohbet senin onayını bekliyor demektir. Tıklayınca:

- Remote Control ile kaç sohbete ulaşılabildiği, hangilerini RC Keeper'ın, hangilerini Desktop'ın açık tuttuğu,
- klasör güveni sorusunda bekleyen sohbetler için klasörle birlikte **Trust folder** / **Don't trust**
  düğmeleri. Cevap senin tıklamandır: rc-keeper ekranda tam bu sorunun olduğunu ve seçtiğin seçeneğin
  işaretli olduğunu kontrol edip Enter'a basar. Diğer sorular için **Answer…** düğmesi Terminal'i açar,
- her sohbet için menü: sabitle, durdur, yeniden başlat, asla açma, klasörü göster,
- ayarlar: en fazla kaç sohbet (ya da **Keep all recent sessions open**: seçilen gün sayısındaki
  bütün sohbetler, en fazla 50), kaç günlük sohbetler, Mac açılınca simgeyi göster,
- servisi durdur/başlat, kayıtları aç.

Otomatik oturumlar açılmaz: içine hiç yazmadığın zamanlanmış görev oturumları ve bir programın
(`claude -p`, SDK, bot) başlatıp senin bir uygulamada açmadığın oturumlar. Birini açık tutmak için
sabitle; hepsini açmak için:
`rc-keeper config open_automated true`.

Uygulama ince bir kabuktur: her şeyi `rc-keeper` komutuyla yapar (`status --json`, `pin`, `config` …).
Uygulamayı kapatmak servisi durdurmaz. `install.sh`, Swift derleyicisi (Xcode ya da Command Line
Tools) varsa uygulamayı derleyip `/Applications`'a kurar ve açar. Yalnızca derlemek için:
`app/build-app.sh`. Uygulamasız kurulum: `RC_KEEPER_NO_APP=1 ./install.sh`.

Seçim kuralı: en fazla 8 oturum, son 7 gün içinde mesajı olanlar, en son kullanılanlar önce.
Sabitlenenler (`pin`) her zaman dahil, hariç tutulanlar (`exclude`) asla. Hepsi ayardan değişir.

Arayüz, komut çıktıları ve kayıtlar İngilizcedir.

## Gereksinimler

- macOS, `/usr/bin/python3` (Xcode Command Line Tools)
- Claude Code CLI (`claude`), bir Claude aboneliğiyle giriş yapılmış
- tmux: `brew install tmux`

## Kurulum ve kaldırma

### Kurulum

```bash
brew install tmux                     # yüklü değilse
git clone https://github.com/marcusaraz/rc-keeper.git
cd rc-keeper
./install.sh
```

`install.sh` şunları yapar:

1. Menü çubuğu uygulamasını derler, imzalar ve `/Applications/RC Keeper.app` olarak kopyalar
   (`/Applications` yazılabilir değilse `~/Applications`).
2. Çekirdeği `~/Library/Application Support/rc-keeper/` klasörüne kopyalar, `rc-keeper` komutunu
   `~/.local/bin` içine bağlar.
3. Arka plan servisini kurar (`~/Library/LaunchAgents/local.rc-keeper.plist`); servis her oturum
   açılışında başlar.
4. Uygulamayı açar. Uygulama ilk açılışta kendini açılış öğesi yapar; simgesi menü çubuğunda
   görünür.

macOS, RC Keeper'ın Belgeler klasörüne ya da harici diske erişmesine izin verip vermeyeceğini
sorduğunda izin ver (bkz. [Klasör erişimi](#klasör-erişimi)).

Menü uygulaması olmadan kurmak için: `RC_KEEPER_NO_APP=1 ./install.sh`. Sadece uygulamayı
derlemek için: `app/build-app.sh`.

### Güncelleme

```bash
cd rc-keeper
git pull
./install.sh
```

`install.sh`'ı yeniden çalıştırmak ayarları, durumu ve kayıtları korur.

### Kaldırma

```bash
cd rc-keeper
./uninstall.sh
```

`uninstall.sh` uygulamayı kapatır, servisi durdurur ve rc-keeper'ın açtığı Claude oturumlarını
kapatır (yalnızca kendi tmux soketindekileri). Sonra uygulamayı, açılış öğesini, servisi,
`rc-keeper` komutunu, ayarları, durumu ve kayıtları siler. Sohbet kayıtlarına
(`~/.claude/projects/*.jsonl`) dokunmaz.

Geride iki şey kalır:

- RC Keeper'a verdiğin klasör erişim izni. İstersen *System Settings > Privacy & Security*
  bölümünden kaldır.
- İndirdiğin `rc-keeper` klasörü. Elle sil.

Uygulamayı Çöp Kutusu'na sürükleyerek kaldırma: servis uygulamanın içindeki bir programla
çalıştığı için durmadan yeniden başlayıp hata verir, ayarlar da geride kalır. `./uninstall.sh`
kullan.

### Yeniden başlatmadan sonra kendiliğinden açılma

Açılışta çalışması için: System Settings > Users & Groups > *Automatically log in as*
(FileVault açıksa yoktur; yeniden başlatmadan sonra bir kez şifre gerekir). Energy ayarlarında
uykuyu kapat, *Start up automatically after a power failure* seçeneğini aç.

### Klasör erişimi

macOS bir kez **RC Keeper**'ın Belgeler klasörüne ya da harici diske erişip erişemeyeceğini sorar.
İzin ver: Claude Code okuyamadığı bir klasörde oturum açamaz. Servis, bu izin RC Keeper'a ait olsun
diye uygulamanın içindeki küçük bir programla (`rc-keeper-agent`) çalışır.

Uygulama varsayılan olarak ad-hoc imzalanır; macOS izni bu imzaya bağladığı için her yeniden
derlemeden sonra tekrar sorar. Kendi sertifikanla imzalayıp izni güncellemelerde korumak için:

```bash
echo "Developer ID Application: Adın (TAKIMID)" > ~/.config/rc-keeper/sign-identity
./install.sh
```

Açık oturumlar, izin duruyorken de bu erişimi kaybedebilir. rc-keeper bunu her taramada kontrol
eder. Olursa oradaki oturumları açmayı denemeyi bırakır, onları `no access` olarak işaretler ve
panelde **No access to …** uyarısıyla **Restart sessions** düğmesini gösterir
(`rc-keeper restart --sessions`). Bu, rc-keeper'ın açık tuttuğu bütün oturumları kapatıp yeniden
açar; o yüzden kendiliğinden yapmaz.

## Komutlar

| Komut | İş |
| --- | --- |
| `rc-keeper status [--json]` | canlı (`live`), başlatılıyor (`starting`), hatalı (`failed`), bekleyen oturumlar |
| `rc-keeper scan --dry-run` | hiçbir şey başlatmadan neyi açıp kapatacağını gösterir |
| `rc-keeper start` / `stop` / `restart` | servis (araçtaki oturumlarla birlikte) |
| `rc-keeper start\|stop\|restart <oturum>` | tek oturum |
| `rc-keeper restart --sessions` | araçtaki bütün oturumları kapatıp yeniden açar, servis çalışmaya devam eder; kaybolan klasör erişimini düzeltir |
| `rc-keeper pin\|unpin\|exclude\|include <oturum\|klasör>` | seçim listeleri |
| `rc-keeper config [ayar [değer]]` | ayarları göster ya da değiştir: `max_sessions`, `keep_all`, `open_automated`, `max_age_days`, `interval_seconds`, `restore_closed_app_sessions`, `chrome`, `permission_mode` |
| `rc-keeper attach <oturum>` | araçtaki oturumun terminaline bağlan (Ctrl-b d ile ayrıl) |
| `rc-keeper answer <oturum> trust\|exit` | klasör güveni sorusunu senin seçiminle cevapla |
| `rc-keeper logs [-f]` | kayıtlar |

`<oturum>` tam oturum kimliği ya da en az birkaç karakterlik önekidir (`status` ilk 8 karakteri gösterir).

## Dosyalar

- Ayar: `~/.config/rc-keeper/config.json` (açıklamalar betiğin başındaki `DEFAULT_CONFIG`'de)
- Durum: `~/.local/state/rc-keeper/`
- Kayıt: `~/Library/Logs/rc-keeper/rc-keeper.log` (1 MB × 5, döner)
- Menü uygulaması: `/Applications/RC Keeper.app` (yazılamıyorsa `~/Applications`)
- tmux: ayrı bir soket (`tmux -L rc-keeper`), senin tmux oturumlarına dokunmaz.

## Güvenlik ve sınırlar

- Oturum kayıtları (`~/.claude/projects/**/*.jsonl`) yalnızca okunur. `~/.claude/sessions`
  altında yalnızca `*.json` okunur. Token, anahtar ya da çerez okunmaz, saklanmaz.
- İzinleri gevşeten bayrak kullanılmaz. Oturumlar Claude Code'daki varsayılan izin kipinle açılır.
- Oturumlara yalnızca birkaç temel ortam değişkeni (`HOME`, `PATH`, `LANG` vb.) aktarılır.
- Anthropic'e doğrudan istek atılmaz. Ağ kontrolü `scutil -r` ile yapılır, HTTP isteği gitmez.
- `--resume` açılışta bir kota kontrolü yapar ve kayda 0 token'lık sentetik bir satır yazar.
  Boşta beklerken model çağrısı olmaz.
