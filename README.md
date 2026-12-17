# Adacık

**İndir:** [Adacik.dmg](../../releases/latest) · macOS 14 Sonoma veya üzeri · Apple Silicon ve Intel

MacBook'un kamera çentiğini müzik, bildirimler ve dosyalar için canlı bir adaya çeviren menü çubuğu uygulaması.

- **Müzik çalarken:** çentiğin iki yanında kapak görseli ve hareketli ekolayzır
- **Şarkı değişince:** ada kısa bir süre büyüyüp şarkı ve sanatçı adını gösterir
- **Fareyi çentiğe getirince:** yaylı animasyonla açılır ve trackpad'den hafif bir titreşim gelir
  - Kapak, şarkı, sanatçı, sürüklenebilir ilerleme çubuğu
  - Karıştır, 15 sn geri, önceki, oynat/duraklat, sonraki, 15 sn ileri, tekrar
  - Ses seviyesi (çentiğin sağında)
  - Bir şey çalmıyorsa saat, tarih ve Spotify / Müzik kısayolları
- **Şarkı sözleri:** satır satır senkron sözler adanın altında kayarak akar (kaynak: lrclib.net)
- **Pil:** açık panelde pil yüzdesi ve şarj durumu
- **Şarj kablosu takılınca / çıkarılınca:** yeşil parıltılı, dolan pil animasyonlu bildirim
- **AirPods bağlanınca:** ikon yaylı animasyonla gelir, pil halkası dolar (sol/sağ/kutu)
- **Dosya rafı:** dosyaları çentiğe sürükle → adaya bırak ya da AirDrop ile gönder; raftan alıp istediğin yere sürükle (dosyalar kopyalanmaz, yalnızca yeri hatırlanır)
- **Ayna:** açık adanın sağ üstündeki kamera butonuna tıklayınca adada kamera görüntün açılır; ada kapanınca veya sekme değişince kamera hemen kapanır (görüntü kaydedilmez)
- **Ses çıkışı seçici:** açık adanın sağ üstündeki hoparlör/AirPods simgesiyle çıkışı AirPods, Mac hoparlörü veya monitör arasında değiştir
- **Ekran görüntüsü önizlemesi:** ekran görüntüsü alınca (panoya kopyalananlar dahil) ada küçük resmiyle aşağı açılır; üzerine gelince kopyala, düzenle, rafa ekle, Finder'da göster, çöpe at veya sürükleyip bırak
- **Şarj tahmini:** pil simgesinin üzerine gelince kalan/dolma süresi; boşta açılan adada "3 sa 20 dk kaldı"; düşük pil uyarısında kalan süre
- **Ses seviyesi:** ses tuşlarına basınca ada iki yana açılıp ses çubuğunu gösterir
- **Kamera / mikrofon:** kullanımdayken çentikte yeşil (kamera) / turuncu (mikrofon) nokta yanar; mikrofonu kullanan uygulamanın adı gösterilir
- **Düşük pil:** pilde %20 ve %10'a inince kırmızı, sallanan pil uyarısı
- **Wi-Fi / internet:** bağlantı kopunca ve geri gelince kısa bildirim (uykudan uyanırken gösterilmez)
- **Zamanlayıcı / Pomodoro:** adadan 1-30 dk zamanlayıcı veya 25+5 Pomodoro; kapalı adada kalan süre görünür, bitince ses ve bildirim
- **Takvim:** bugünün etkinlikleri, toplantıdan 5 dk önce hatırlatma, Zoom / Meet / Teams bağlantısına tek tıkla katılma (izin isteğe bağlı)
- **İndirme ilerlemesi:** Safari veya Chrome'da dosya inerken çentiğin yanında ilerleme, bitince bildirim
- **Renk seçici:** ekrandan renk al, renk kodu panoya kopyalansın
- **Yapay zekâ ajanları:** Claude Code çalışırken çentikte geçen süre, bitince bildirim, izin isterse adada "İzin ver / Reddet" (cevaplanmayan izin terminale düşer, hiçbir şey kendiliğinden onaylanmaz); "Pencereye git" ile ajanın terminaline geç. Codex için bitti bildirimi. Bağlantı yalnızca Ayarlar'dan "Bağla" denince kurulur.
- **Kullanım sayacı:** Claude Code'un bu Mac'teki kayıtlarından bugünkü yanıt ve token sayısı
- **Mac içi yapay zekâ:** ekran görüntüsündeki metni kopyala (Vision); macOS 26'da panodaki metni özetle, İngilizceye / Türkçeye çevir, düzelt (Apple Intelligence, internetsiz)
- **Uyanık kal:** fincan butonuyla Mac uyumasın; ajan çalışırken kendiliğinden
- **Cam görünüm:** macOS 26'da çentiksiz Mac'lerde sistemin cam malzemesi (isteğe bağlı)
- **Ayarlar penceresi:** tüm özellikler, açılma gecikmesi, şarkı adını hep göster, raftaki dosyaları otomatik kaldırma
- Menü çubuğu → Animasyonları dene ile tüm bildirimler önizlenebilir
- Spotify ve Apple Music desteklenir; hangisi çalıyorsa onu gösterir
- Çentiği olmayan ekranlarda ada, menü çubuğunun ortasında görünür

## Derleme

    ./build.sh                    # build/Adacık.app
    Tools/snapshot.sh <klasör>    # arayüzün PNG önizlemeleri

## İzinler

Yalnızca **Otomasyon** izni gerekir (Spotify / Müzik'i kontrol etmek için). İlk açılışta macOS sorar. Takvim izni yalnızca takvim sekmesini kullanırsan istenir.

Şarkı sözleri varsayılan olarak kapalıdır. Menüden açılırsa çalan şarkının adı, sanatçısı, albümü ve süresi lrclib.net'e gönderilir.

## Kurulum

1. [Son sürümden](../../releases/latest) `Adacik.dmg` dosyasını indir ve aç.
2. Adacık'ı "Uygulamalar" klasörüne sürükle, oradan aç.
3. macOS "Apple doğrulayamadı" derse: Sistem Ayarları → Gizlilik ve Güvenlik → "Yine de Aç". Uygulama ücretsiz olduğu için Apple'ın ücretli imzasını taşımıyor.

## Gizlilik

Hesap, reklam, izleme yok. Ayrıntılar: [GIZLILIK.md](GIZLILIK.md)

## Lisans

[MIT](LICENSE). Yazılım olduğu gibi, hiçbir garanti verilmeden sunulur.

## Yapay zekâ ajanı izinleri

Adadan verilen her izin, terminalde verilmiş gibi geçerlidir: ajan o komutu çalıştırır. "İzin ver" yanlış bir tıklamayla çalışmaz: yarım saniye basılı tutmak gerekir. Bağlantı da yalnızca Ayarlar penceresinde "Bağla"ya tıklayınca kurulur (Enter tuşu bağlamaz). İzin vermeden önce komutun tamamını oku (uzun komutlar kaydırılarak okunur, hiçbir kısmı gizlenmez). Adacık hiçbir isteği kendiliğinden onaylamaz; cevaplanmayan istek terminale düşer. Verilen izinlerin sorumluluğu kullanıcıya aittir ([MIT lisansı](LICENSE): yazılım garantisiz sunulur).

## Yasal not

Adacık bağımsız bir açık kaynak projedir; Apple Inc. veya Spotify AB ile bağlantılı değildir ve onlar tarafından desteklenmez. Marka adları yalnızca uyumluluğu belirtmek için kullanılır. Ayrıntılar: [MARKALAR.md](MARKALAR.md) · Bileşenler: [UCUNCU-TARAF.md](UCUNCU-TARAF.md)

Şarkı sözleri lrclib.net'ten alınır ve hakları sahiplerine aittir; Adacık sözleri saklamaz veya dağıtmaz, yalnızca ekranda gösterir.
