# Islet

[English](README.md) · **Türkçe**

MacBook çentiğini canlı bir "ada"ya çeviren, açık kaynaklı bir macOS menü çubuğu uygulaması.
Alcove, NotchNook gibi çentik uygulamalarından esinlenildi; tüm kod, ikon, duvar kâğıdı ve
görseller özgündür, başka bir uygulamadan kod, ses, video ya da marka kullanılmaz.

> **Not:** Arayüz şimdilik Türkçe. Bazı özellikler Apple'ın özel (private) API'lerini kullanır,
> yüzle kilit açma Mac parolanı Anahtar Zinciri'nde saklar. Ayrıntılar: [Güvenlik ve gizlilik](#güvenlik-ve-gizlilik).

## Özellikler

| Alan | Ne yapar |
| --- | --- |
| **Notch adası** | Fiziksel notch'a oturan siyah ada; üzerine gelince/tıklayınca genişler, yaylı animasyonlar, isteğe bağlı kontrast çerçevesi, notch olmayan ekranlarda simüle notch |
| **Şu an çalan** | Music, Spotify ve tarayıcıdaki müzik (YouTube Music, YouTube, Apple Music web, SoundCloud, Deezer… — Chrome, Brave, Edge, Arc, Vivaldi, Safari), izin verilirse diğer uygulamalar (MediaRemote). Albüm kapağı, kapaktan renk, ses dalgası animasyonu, ilerleme çubuğu (sürükleyerek sarma), oynat/duraklat/ileri/geri, şarkı değişince kısa bildirim |
| **Ses & parlaklık göstergesi** | Sistem göstergesinin yerine notch'ta gösterge (Erişilebilirlik izniyle tuşları yakalar, ⌥⇧ ile ince adım). İzin olmadan da ses değişiklikleri gösterilir |
| **Pil** | Şarj takıldı/çıkarıldı, düşük pil (eşik ve ses ayarlı), düşük güç modu bildirimleri, kalan süre |
| **Takvim** | Bugünün/yarının etkinlikleri, etkinlikten N dk önce hatırlatma, Zoom/Meet/Teams bağlantısı varsa **Katıl** düğmesi, saat başı çan |
| **Kulaklıklar** | AirPods/Beats/Bluetooth ses cihazı bağlanınca/ayrılınca, mümkünse pil yüzdesiyle |
| **Dosya tepsisi** | Dosyaları notch'a sürükle → tepside dursun; sonra başka yere sürükle, AirDrop ile gönder, Finder'da göster |
| **Hareketler** | Notch üzerinde iki parmakla: sola/sağa = sonraki/önceki şarkı, aşağı/yukarı = aç/kapat |
| **Ekran** | Dahili ya da ana ekran seçimi, tam ekranda gizleme, ekran kaydında gizleme, notch genişlik/yükseklik ince ayarı |

### Portal, kilit ekranı, canlı duvar kâğıdı, ekran efektleri

- **AirDrop Portalı (iPhone ⇄ Mac)** — iPhone'dan AirDrop ile gelen dosyalar ekranın sağ
  kenarında açılan bir portaldan (gökkuşağı, galaksi, volkan, kutup ışığı) fırlayıp sağ üstteki
  rafa iner. Ters yön: dosyayı ekranın sağ kenarına sürükle ya da notch'taki Portal sekmesine bırak;
  portal onu içine çeker ve AirDrop penceresi açılır. Wi-Fi/QR ile tarayıcıdan aktarım isteğe
  bağlıdır (Ayarlar › Portal › Wi-Fi portalı) ve varsayılan olarak kapalıdır.
- **Kilit ekranı** — ekran kilitliyken büyük saat/tarih ve büyük kapaklı müzik kartı (kapaktan
  cam / koyu / saydam), ilerleme, oynat/ileri/geri ve ses kaydırıcısı. Şifre alanı açık kalır.
  `islet://lockscreen/preview` ile kilitlemeden önizlenir.
- **Duvar kâğıtları** — 13 hareketli (Kutup ışığı, Okyanus, Gün batımı, Bulutsu, Orman, Lav,
  Şeker, Gece yarısı, Nane, Şeftali, Dalgalar, Yıldızlar, Işık topları) ve 6 hareketsiz (Kum tepeleri,
  Dağlar, Gece göğü, Pastel dalgalar, Bauhaus, Parıltı) duvar kâğıdı; hepsi kodla çizilir, ekranın
  çözünürlüğünde üretilir. Kendi resimlerini (JPEG, PNG, HEIC, WebP, GIF…) ve videolarını (MP4/MOV)
  *Resim ekle… / Video ekle…* ile ya da sürükleyip bırakarak ekleyebilirsin. Videolar isteğe bağlı
  sesli oynar, müzik çalarken kısılır; masaüstü görünmediğinde durur, istenirse kilit ekranında da
  oynar. Ayarlar › Duvar Kâğıdı.

  ![Hareketsiz duvar kâğıtları](docs/wallpapers-still.png)
  ![Hareketli duvar kâğıtları](docs/wallpapers-live.png)
- **Ekran efektleri** — kar (ekranın altında birikir), yağmur, çamur sıçraması, sonbahar
  yaprakları, kiraz çiçekleri, konfeti, kalpler, baloncuklar, ateş böcekleri. Tıklamaları
  engellemez, Core Animation ile ~%1-2 CPU. Notch'taki ❄︎ düğmesi veya menü çubuğundan açılır.

### Araçlar

- **Zamanlayıcı / Pomodoro** — hazır süreler ve özel süre; çalışırken notch'ta geri sayım halkası
- **Hızlı notlar** — genişletilmiş adada otomatik kaydedilen not alanı
- **Pano geçmişi** — son 30 metin, sadece bellekte; şifre yöneticisi içerikleri atlanır
- **Kahve modu** — Mac'i uyanık tutar: süresiz ya da 15 dk – 8 sa (fincana sağ tık, menü çubuğu veya Ayarlar › Kahve & Klavye Kilidi). Ekranı da açık tutar, ekran koruyucuyu ve otomatik kilidi engeller, pil belirlenen seviyenin altına inince kendiliğinden kapanır, istenirse şarjdayken kendiliğinden açılır. Islet yeniden açılınca kaldığı yerden sürer.
- **Klavye kilidi** — ⌃⌥⌘L ile (değiştirilebilir) tüm tuşlar, değiştiriciler, ses/parlaklık/medya tuşları engellenir; klavyeyi silmek ya da kedi için. Ekranın ortasındaki kartta engellenen tuşlar sayılır, "Kilidi aç" düğmesi ve kısayol her zaman çalışır. İsteğe bağlı olarak tıklamalar da engellenir ve belirli bir süre sonra kendiliğinden açılır.
- **Uygulama temizleyici** — Ayarlar › Uygulama Temizleyici: bir uygulamayı seç ya da sürükle; destek dosyaları, önbellekler, tercihler, kapsayıcılar, günlükler, çerezler ve başlatma ajanlarıyla birlikte Çöp Kutusu'na taşır (açıksa önce kapatır). *Sahipsiz dosyalar* sekmesi silinmiş uygulamalardan kalanları bulur; hiçbiri kendiliğinden seçilmez.
- **Bekleme modu** — Mac'i masa ya da başucu saatine çevirir: 12 saat yüzü (Dev, İnce, Gazete, Üst üste, Çevirmeli, LED, Nokta vuruşlu, Analog, Sade analog, Halkalar, Sözcükler, Pano) ve 12 hareketli arka plan (kuzey ışıkları, gün batımı, okyanus, yıldızlar, lav lambası, neon ızgara, yağmur, kar, bokeh, renk ağı, duvar kâğıdın, siyah). Renk, kalınlık, boyut, cam kart, saniye, tarih, hava durumu, pil; gece kırmızı ve kısık, ekran izine karşı yavaş kayma. Elle, kısayolla, şarja takılınca ya da belirli bir süre boşta kalınca açılır; bir tuş ya da tıklama kapatır.
- **`islet://` URL komutları** — Kestirmeler, Raycast, Alfred veya terminalden kontrol:

```
islet://toggle   islet://expand?tab=tray   islet://collapse   islet://settings?section=hud
islet://timer?minutes=25   islet://timer/stop   islet://keep-awake   islet://keep-awake?minutes=60   islet://keep-awake/off
islet://keyboard-lock   islet://standby   islet://cleaner
islet://play-pause   islet://next   islet://previous
islet://demo?kind=volume|brightness|battery|airpods|event|track|timer
islet://effect?kind=snow|rain|mud|leaves|sakura|confetti|hearts|bubbles|fireflies   islet://effect/stop
islet://wallpaper/toggle   islet://lockscreen/preview?seconds=8
islet://portal   islet://portal/send-clipboard
islet://agents   islet://prompter   islet://weather
```

### Yapay zekâ ajanları, hava durumu, şarkı sözleri

- **Yapay zekâ ajanları (Claude Code):** Claude çalışırken çentikte dönen bir kıvılcım ve geçen süre görünür; bitince haber verir. İzin istediğinde çentik turuncu yanar, **İzin ver / Reddet / Terminalde sor** düğmeleri çıkar. Riskli komutlar (rm -rf, sudo, git push --force…) kırmızıyla işaretlenir. Ayarlar → Yapay Zekâ Ajanları → "Claude Code'a bağla" düğmesi `~/.claude/settings.json` dosyasına kancaları ekler (önce yedek alınır). Bağlantı yalnızca 127.0.0.1 üzerinden, anahtarla çalışır. Islet kapalıysa ya da cevap vermezsen Claude her zamanki gibi kendi penceresinde sorar.
- **Kısayol yankısı:** ⌘C / ⌘X / ⌘V / ⌘Z / ⌘S ve ekran görüntüsü kısayollarına çentik kısa bir onayla ve kenar parlamasıyla karşılık verir. Kopyalananın önizlemesi de görünür. Yapıştır, geri al ve ekran görüntüsü için Erişilebilirlik izni gerekir.
- **Hava durumu:** Open-Meteo'dan alınır. Başlıkta sıcaklık görünür; tıklayınca saatlik ve 3 günlük tahmin açılır. Şehir Ayarlar → Hava Durumu'ndan seçilir.
- **Senkron şarkı sözleri:** Çalar karttaki ❝ düğmesine basınca sözler LRCLIB'den alınır ve müzikle birlikte akar.
- **Ses çıkışı seçici:** Çalar kartındaki hoparlör düğmesiyle sesi hoparlör, AirPods ya da AirPlay cihazına geçirebilirsin.
- **Teleprompter:** Prompter sekmesine metnini yapıştır ve Başlat'a bas. Metin kameranın hemen altından akar. Hız, yazı boyutu ve ayna ayarı var; dokununca durur.

## Derleme ve kurulum

Gereksinim: macOS 15+, Xcode 16+ (Swift 6 araç zinciri).

```bash
./scripts/build.sh                 # build/Islet.app üretir
./scripts/build.sh --install --run # /Applications'a kurar ve açar
```

Betik, anahtar zincirinde bir "Apple Development" sertifikası varsa onunla imzalar (böylece
gizlilik izinleri her derlemede sıfırlanmaz); yoksa ad-hoc imzalar. `SIGN_IDENTITY` ile
başka bir kimlik verilebilir.

### Çamaşır ipi ve pencere yerleştirme

- **Çamaşır ipi:** Son ekran görüntülerin ve kopyaladıkların (görsel, metin notu, bağlantı kartı) menü çubuğunun hemen altındaki bir ipe metal mandallarla asılır; yeni ekran görüntüsü çekildiği yerden uçarak ipe konar. İpte kaç tane duracağını Ayarlar › Çamaşır İpi'nden seçersin (5–50 ya da *Sığdığı kadar*): sınır dolunca en eski (sabitlenmemiş) olan düşer. *Ekran görüntülerini yönet* açıksa ekran görüntüleri Masaüstü yerine Islet'in klasörüne kaydedilir, kayan küçük resim çıkmaz ve düşen ekran görüntüsünün dosyası Çöp Kutusu'na gider. Islet kapanınca macOS ekran görüntüsü ayarların geri gelir. İp ⌃⌥T ile iner/kalkar (kısayol değiştirilebilir), yeni bir şey asılınca ve imleç menü çubuğunda durunca da iner. Fotoğrafa tıkla: Hızlı Bakış; çift tıkla: aç; sürükle: istediğin yere bırak; sağ tık: Kopyala, Paylaş, Masaüstüne kaydet, Sabitle, İndir, Soldakileri/Sağdakileri indir, Çöp Kutusu'na taşı… Kendiliğinden inen ip, imleç bir fotoğrafın üzerine gidip bir an durana kadar tıklamaları alttaki pencereye geçirir; menü çubuğunda bir menü ya da simgenin üzerinde durmak ipi indirmez. ✕ ile Çöp Kutusu'na giden dosya *Geri as* ile geri gelir. İpin sağ ucundaki çöp kutusu düğmesi, sağ tıktaki *Tümünü sil* ya da ⌃⌥⌫ (değiştirilebilir) sabitlenmemiş her şeyi tek seferde indirir; *Geri as* hepsini geri getirir. Kısayolla indirilen ip, imleç üzerinde değilse 20 saniye sonra kendiliğinden kalkar (Ayarlar'dan 10 sn – hiç). Tendedero kuruluysa ilk açılışta onun ayarları aktarılır.
- **Pencere yerleştirme:** fn tuşunu basılı tut, imleci bir yöne götür, bırak: kenarlar yarım, köşeler çeyrek ekran; hiç oynatmadan bırakırsan pencere ekranı kaplar. İmlecin etrafında halka şeklinde bir menü ve pencerenin gideceği yeri gösteren buzlu bir önizleme çıkar. Tuş basılıyken ← → ↑ ↓ yarım/çeyrek, Boşluk ekranı kaplar, Return ortalar, Z ilk boyutuna döndürür, Esc vazgeçer. Tetikleyici tuş, gecikme, önizleme boşluğu/köşe/kenar ve animasyon hızı ayarlanabilir. Erişilebilirlik izni gerekir. Loop da açıksa ikisi aynı anda çalışır; birini kapat.

### Yeni: menü çubuğu, halı, Face ID, Terminal

- **Menü çubuğu düzenleyici:** Menü çubuğuna bir ‹ ok ve ince bir │ çizgi eklenir. Gizlemek istediğin simgeleri ⌘ basılıyken çizginin soluna sürükle; oka tıklayınca (ya da ⌃⌥B) o simgeler kaybolur, yeniden tıklayınca geri gelir. Açıldıktan sonra 10 saniye içinde kendiliğinden yeniden gizlenir (imleç menü çubuğundayken beklenir). Oka sağ tık ya da ⌥ tık: ayarlar. macOS geniş çizgiyi göstermeyi reddederse Islet bunu fark eder, simgeleri geri açar ve Ayarlar'da macOS'un kendi Menü Çubuğu ayarlarına yönlendirir.
- **Masaüstü halısı:** Masaüstüne simgelerin hemen üstünde, bütün pencerelerin altında duran bir halı serilir; altında kalan simgeler görünmez. *Simgelerin üstüne ört* halıyı masaüstündeki simgelerin hepsini kapatacak şekilde fırlatır. Sürükleyerek taşınır, tıklayınca silkelenir. Beş desen (İran, lacivert, zümrüt, kilim, modern) ve boyut seçilir. Desenler gerçek bir halı gibi düğüm düğüm dokunur: her düğümün kendi gölgesi, yün partilerinden gelen renk bantları (abraş), sarılı kenarlar ve düğümlü püsküller vardır; halı serilirken rulo gibi açılır. **Şeffaf mod** açıkken halı yerinde durur ve altını saklamaya devam eder ama yalnızca duvar kâğıdı görünür. Duvar kâğıdı her zaman kendi dosyasından, macOS'un yerleştirdiği gibi (ölçek, kırpma, dolgu rengi) çizilir; bu yüzden masaüstüyle piksel piksel hizalıdır. Ekrandan alınan görüntü hiçbir zaman çizilmez (kilit açılırken ya da masaüstleri arasında geçerken yakalanan yakınlaşmış görüntü halıyı kaydırmasın diye); dinamik duvar kâğıtlarında yalnızca o an hangi resminin göründüğünü anlamak için küçük bir kopyası dosyadaki resimlerle karşılaştırılır (Ekran Kaydı izni yoksa güneşin konumuna göre seçilir). macOS resmi güneşin yüksekliğine göre değiştirir; Islet de aynı kuralla (konum olarak hava durumu şehri, o yoksa saat diliminin şehri) bir sonraki değişimin ne zaman olacağını hesaplar, o ana yakın yarım dakikada bir ekrana bakar ve macOS yeni resme geçer geçmez halıdakini de değiştirir; geri kalan zamanda beş dakikada bir kontrol eder. Açık/koyu duvar kâğıtları görünüm değişince hemen güncellenir. Üzerine dokununca halı belirip silkelenir, birkaç saniye sonra yeniden kaybolur. ⌥ tek başına bir an basılı tutulunca halı saydamlaşır ve altındaki simgelere tıklanabilir (⌃⌥T gibi kısayollar ya da ⌥ ile yazılan @ gibi karakterler halıyı göstermez).
- **Face ID tarzı animasyon:** Mac kilitliyken çentiğin iki yanında küçük bir kilit ve yüz durur. Kamera bakarken çentik aşağı doğru siyah bir panele açılır ve içinde Face ID yüzü nefes alır gibi atar; tanınınca yüzün köşeleri kapanıp bir halkaya, ortası yeşil bir tike döner ve panel çentiğe geri katlanır (hepsi yaklaşık bir saniye). Tanınmazsa yüz başını sallar. Touch ID ya da parolayla açılınca da aynı açılış oynar. Ayarlar › Kilit Ekranı'ndan açılıp kapanır; renk ve ses seçilebilir, *Önizle* ile denenir.
- **Yüzle kilit açma:** Ayarlar › Kilit Ekranı › Yüzle Kilit Açma'da *Yüzümü tanıt…* ile kamera penceresi açılır; önce düz bakılır, sonra baş yavaşça çevrilerek çevredeki çizgiler doldurulur. Mac parolası bir kez girilir (Islet doğrular, Anahtar Zinciri'nde saklar). Yüz kaydı bitince pencere parolayı da ister ve özelliği açar. Mac kilitliyken ekran kendiliğinden kararmaz ve kamera kilit açılana kadar bakar: yüz görülünce çentik açılır ("Açmak için göz kırp"), sahibi göz kırptığı anda Islet parolayı kilit ekranına yazıp açar; tuşa basmak gerekmez. Göz kırpma hem yüz noktalarından hem göz bölgesinin piksellerinden anlaşılır; gözler en az iki kare üst üste kapalı görünmeli, tek karelik bir kamera takılması (örneğin tutulan bir fotoğrafta) göz kırpma sayılmaz. Ekran yine de kararırsa kamera seyrek bakmayı sürdürür ve biri gelince ekranı kendisi yakar (bu uyanış "aç" sayılmaz, yine göz kırpmak gerekir). Mac uyandırılınca (kapak, tuş, trackpad, ekran koruyucu) ya da imleç çentiğe gidince birkaç saniye boyunca göz kırpma da beklenmez (istenirse bu durumda da beklenir, fotoğrafla açılmasın diye). Kilitledikten sonraki ilk 3 saniye kendiliğinden bakmaz (kilitleyip kalkarken arkadan açılmasın). Ne olduğu (sayılar, olaylar; görüntü ya da parola değil) ~/Library/Logs/Islet/face-unlock.log dosyasına yazılır. Kilit başına en fazla iki kez parola yazar. Yüzü, Apple'ın Fotoğraflar'da kişileri ayırmak için kullandığı yüz kimliğiyle karşılaştırır (genel bir resim benzerliğiyle değil): yalnızca tanıtırken kaydedilen yüz kabul edilir, en az dört kare art arda eşleşmeli, açık seçik başka bir yüz görülünce sayım sıfırlanır. Açılışlardan yeni yüz öğrenmez; böylece bir kez yanlışlıkla açan biri kendini kalıcı olarak ekleyemez. Bu yüz kimliği aracı bulunmayan bir macOS'ta yüzle açma kapalı kalır, daha zayıf bir yönteme geri dönmez; eski yöntemle yapılmış yüz kaydı kilidi açmaz, ayarlar yeniden tanıtmayı ister. *Dene…* ile tanıma kilitlemeden denenir. Menü çubuğundaki Islet menüsünden (*Yüzle Kilit Açma*) ya da çentikteki kahve düğmesine sağ tıklayarak tek tıkla kapatılıp açılır; kapalıyken kilitte kamera hiç açılmaz ve ekran her zamanki gibi kararır. Erişilebilirlik ve kamera izni gerekir. Bu, derinlik ölçen gerçek bir Face ID değildir: normal kamerayla yüz karşılaştırır, tek yumurta ikizi ya da bir video (tuşla istenen bakışlarda fotoğraf da) kilidi açabilir; Touch ID daha güvenlidir.
- **Terminal görünümü:** Ayarlar › Terminal Görünümü'nde yedi renk teması, yazı tipi (Terminal'in SF Mono'su dahil), boyut, satır/harf aralığı, imleç şekli ve yanıp sönmesi seçilir; canlı önizlemede görülür. Arka plana masaüstü duvar kâğıdın ya da seçtiğin bir resim konabilir: *Okunabilirliği koru* açıkken resim bulanıklaştırılır ve üstüne temanın rengi, yazıyla arka planın en zor yeri arasında en az 7:1 kontrast kalana kadar koyulaştırılır. *Terminal'e uygula*, Terminal'e “Islet” adında bir profil ekler ve varsayılan yapar; diğer profillere dokunmaz, *Eski görünüme dön* önceki profile geri döner.

### Yeni: masaüstü widget'ları, takvim, iPhone ikinci ekran

- **Masaüstü widget'ları:** Ayarlar › Widget'lar'daki galeriden (önizlemeler canlıdır) bir widget seçip *Ekle*'ye bas; masaüstüne, simgelerin üstüne ve pencerelerin altına yerleşir. *Ekle*'nin okundan Küçük / Geniş / Büyük seçilir. Arka planından tutup sürükle, bıraktığın yerde hizaya oturur; sağ tıkla boyutunu değiştir, çentiğe taşı ya da kaldır. Ayarlar'dan *Yerlerini kilitle* ve *Cam / Koyu* görünüm seçilir. 22 çeşit var:
  - Saat ve takvim: Saat, Dünya Saati, Ay Takvimi, Yaklaşanlar, Geri Sayım, Zaman Akışı (gün/hafta/ay/yıl ne kadar geçti)
  - Müzik: Şarkı (kapak, ilerleme, kontroller), Plak (çalarken dönen, kapağı etiket olan bir plak), Şarkı Sözleri (satır satır akar; sözler LRCLIB'den gelir, yalnızca şarkı adı/sanatçı/albüm/süre gönderilir)
  - Hava ve gökyüzü: Hava Durumu, Gün Işığı (gün doğumu/batımı, hava durumundaki şehirden hesaplanır), Ay Evresi
  - Mac: Sistem, Ağ Hızı, Pil, Kısayollar (uyanık kal, klavye kilidi, bekleme, halı)
  - Üretkenlik: Zamanlayıcı, Kronometre, Yapışkan Not, Uygulamalar · Kişisel: Fotoğraf, Günün Sözü (atasözü)
  Aynı widget'lar çentiğin *Widget'lar* sekmesine de konabilir (oradaki + ile ya da galeride *Nereye: Çentik*).
- **Takvim:** Çentikteki takvim kartında hafta şeridi (etkinlikli günlerde nokta), sıradaki etkinlik için geri sayım ve ilerleme çubuğu, toplantı bağlantısı varsa *Katıl* düğmesi; Takvim sekmesinde ay görünümü. + ile Türkçe yazarak etkinlik eklenir: “yarın 15:00 kahve”, “haftaya salı saat 14 dişçi 30 dk”, “12 aralık sunum”, “Cuma 9.30-11 toplantı”.
- **iPhone'u ikinci ekran yapmak:** Ayarlar › iPhone Ekranı'nda aç, karekodu iPhone kamerasıyla okut ve Safari'de aç (tam ekran için Paylaş › Ana Ekrana Ekle). Mac'e iPhone boyutunda sanal bir ekran eklenir; pencereleri sürükleyip oraya taşıyabilirsin. Dokun = tıkla, iki kez dokun = çift tıkla, sürükle = sürükle, iki parmak = kaydır, basılı tut = sağ tık, ⌨︎ = klavye. Ekran alanı (Büyük yazı … En çok alan) ve görüntü (Akıcı / Dengeli / Keskin) seçilir. iPhone ayrıldıktan 20 saniye sonra ekran kaldırılır, pencereler Mac'e döner. Bağlantı yalnızca yerel ağda ve gizli bir anahtarla açılır; *Yeni anahtar* eski karekodu geçersiz kılar.

## İzinler

| İzin | Neden |
| --- | --- |
| Erişilebilirlik | Ses/parlaklık tuşlarını yakalayıp sistem göstergesinin yerine geçmek; fn ile pencere yerleştirme; klavye kilidi |
| Masaüstü klasörü | *Ekran görüntülerini yönet* kapalıyken Masaüstüne düşen ekran görüntülerini ipe asmak |
| İndirilenler klasörü | AirDrop ile gelen dosyaları fark etmek |
| Otomasyon (Music/Spotify) | Çalan şarkıyı okumak ve kontrol etmek (ilk kullanımda macOS sorar) |
| Otomasyon (Terminal) | Terminal görünümünü uygularken “Islet” profilini varsayılan yapmak ve açık pencerelere uygulamak |
| Takvim | Etkinlikleri göstermek |
| Bluetooth | Kulaklık bağlantılarını göstermek |
| Yerel ağ | İsteğe bağlı Wi-Fi portalı ile tarayıcıdan dosya almak / göndermek; iPhone ekranını yayınlamak |
| Ekran ve Sistem Ses Kaydı | iPhone ekranı açıkken sanal ekranın görüntüsünü iPhone'a göndermek (ilk bağlantıda macOS sorar) |
| Otomasyon (tarayıcılar) | Tarayıcıda çalan şarkıyı okumak; tarayıcıda ayrıca *Apple Events'ten JavaScript'e izin ver* açık olmalı (Chrome: Görünüm › Geliştirici, Safari: Geliştir menüsü) |

Hepsi Ayarlar → İzinler bölümünden yönetilebilir.

## Bilinen sınırlamalar

- macOS 15.4'ten beri Apple, MediaRemote ile "şu an çalan" bilgisini üçüncü parti uygulamalara
  kısıtlıyor. Music, Spotify ve tarayıcıdaki müzik desteklenir; diğer uygulamalar (ör. masaüstü
  YouTube Music istemcileri, VLC) macOS izin verirse görünür.
- Kilit ekranı katmanı özel (private) SkyLight API'leri kullanır; macOS güncellemeleri bozabilir.
- İsteğe bağlı Wi-Fi portalı ve iPhone ekranı, iPhone ile Mac aynı Wi-Fi'da olduğunda çalışır (internet üzerinden değil).
- iPhone ekranı, macOS'un özel (private) CGVirtualDisplay API'sini kullanır; macOS güncellemeleri bozabilir. Görüntü JPEG kareler olarak gider: Wi-Fi'a göre biraz gecikme olur, video ya da oyun için değil, belge, sohbet, müzik gibi yan pencereler içindir. Kalem/çoklu dokunma hareketleri (yakınlaştırma) Mac'e iletilmez.
- Odak modu algılama ve canlı ses dalgası (ses yakalama) bu sürümde yok; ses dalgası animasyondur.

## Proje yapısı

```
Sources/Islet/
  App/        main, AppDelegate (servisleri bağlar), menü çubuğu, URL komutları
  Portal/     AirDrop izleyici, kenar portalı efektleri, raf, isteğe bağlı Wi-Fi sunucusu
  Line/       çamaşır ipi: ekran görüntüsü/pano kaynakları, ip, mandallar, uçuş animasyonu
  Snap/       fn ile pencere yerleştirme: olay dinleyici, radyal menü, önizleme, AX pencere taşıma
  Tools/      kahve modu, klavye kilidi, uygulama temizleyici
  Standby/    bekleme modu: saat yüzleri, hareketli arka planlar, tam ekran pencere
  LockScreen/ kilit ekranı katmanı (SkyLight space), saat ve müzik kartı, Face ID animasyonu
  MenuBar/    menü çubuğu simgelerini gizleme (ok + ayraç)
  Rug/        masaüstü halısı: desen çizimi, şeffaf mod için duvar kâğıdı karesi
  Terminal/   Terminal.app profili: tema, yazı, imleç, okunaklı duvar kâğıdı
  Widgets/    widget modeli, 22 widget görünümü, masaüstü pencereleri, galeri ve ayarlar
  PhoneDisplay/ iPhone ikinci ekran: sanal ekran, ScreenCaptureKit yayını, WebSocket, Safari sayfası
  Wallpaper/  duvar kâğıtları: hareketli sahneler, hareketsiz çizimler, kullanıcı kütüphanesi
  Effects/    ekran efektleri (kar, çamur, yağmur…)
  Notch/      panel penceresi, şekil, geometri, durum modeli, fare/hareket takibi
  Views/      kompakt görünümler, HUD, bildirimler, genişletilmiş sekmeler
  Services/   medya, ses, parlaklık, tuş yakalama, pil, takvim, Bluetooth, ekstralar
  Settings/   ayarlar modeli (UserDefaults) ve ayarlar penceresi
Sources/IsletPrivate/  CGVirtualDisplay için Objective-C başlıkları
scripts/      build.sh, make-icon.swift
Resources/    Info.plist, entitlements
```

Geliştirme için `defaults write app.islet.Islet IsletDebug -bool true` ile
`islet://snapshot` (adanın PNG görüntüsünü `$TMPDIR/islet-snapshot.png`'ye yazar),
`islet://debug/media` (Islet'in gördüğü medya durumunu ve Music/Spotify AppleScript sonucunu
`$TMPDIR/islet-media.txt`'ye yazar) `islet://snapshot?target=lockscreen|settings`, `islet://debug/portal-send?path=…` ve
`islet://demo?kind=nowplaying|portal` komutları açılır.

Alcove, NotchNook veya boring.notch açıksa Islet bir uyarı gösterir: iki ada üst üste biner ve
aynı kaydırma hareketine ikisi birden tepki verir.

## Güvenlik ve gizlilik

- **Yüzle kilit açma Face ID değildir.** Normal kamerayla yüz karşılaştırır; derinlik ölçmez.
  Mac parolan Anahtar Zinciri'nde saklanır ve kilit ekranına Islet tarafından yazılır. Tek yumurta
  ikizi, bir video ya da çok benzeyen biri kilidi açabilir. Varsayılan olarak kapalıdır; güvenlik
  önemliyse Touch ID kullan.
- **Özel API'ler:** kilit ekranı katmanı (SkyLight), "şu an çalan" (MediaRemote), iPhone ekranı
  (CGVirtualDisplay), parlaklık (DisplayServices) ve yüz kimliği (Vision'ın yayımlanmamış
  `VNCreateFaceprintRequest` sınıfı) Apple'ın belgelenmemiş arayüzlerini kullanır. macOS
  güncellemeleri bunları bozabilir; uygulama bu yüzden Mac App Store'a uygun değildir ve sandbox
  dışında çalışır.
- **Ağ:** Islet yalnızca istediğin özellikler için ağa çıkar: hava durumu (Open-Meteo), şarkı sözleri
  (LRCLIB; yalnızca şarkı adı/sanatçı/albüm/süre gönderilir). Wi-Fi portalı ve iPhone ekranı yalnızca
  yerel ağda, gizli bir anahtarla çalışır ve varsayılan olarak kapalıdır. Analitik ya da takip yoktur.
- **Pano geçmişi** yalnızca bellekte tutulur; şifre yöneticilerinin gizli işaretlediği içerikler alınmaz.
- **Duvar kâğıdı olarak** internetten bulduğun resimleri ekleyebilirsin ama bunlar telif hakkıyla
  korunuyor olabilir; depoya yalnızca kodla çizilen özgün duvar kâğıtları konmuştur.

Bir güvenlik açığı bulursan issue açabilirsin; lütfen kötüye kullanım ayrıntılarını herkese açık
yazma, önce kısaca haber ver.

## Lisans

[MIT](LICENSE). Apple, Mac, MacBook, Face ID ve Touch ID, Apple Inc.'in ticari markalarıdır;
Islet Apple ile ilişkili değildir.
