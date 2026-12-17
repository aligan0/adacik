# Adacık gizlilik bildirimi

Adacık hesap istemez, kişisel veri toplamaz, reklam göstermez ve analiz/izleme aracı içermez. Geliştiricinin herhangi bir sunucusu yoktur.

## Mac'ten çıkan veriler

| Ne | Nereye | Ne zaman |
|---|---|---|
| Albüm kapağı isteği | Spotify'ın kendi kapak sunucusu (adresi Spotify uygulaması verir) | Spotify'da şarkı çalarken |
| Çalan şarkının adı, sanatçısı, albümü ve süresi | lrclib.net (açık şarkı sözü veritabanı) | Yalnızca menüden "Şarkı sözleri" açıksa. Varsayılan olarak kapalıdır. |

Bu istekler sırasında karşı sunucular, her internet isteğinde olduğu gibi IP adresini görebilir. Bu sunucuların kendi gizlilik kuralları geçerlidir.

## Mac'te kalan veriler

- **Kamera (Ayna):** Görüntü yalnızca ekranda gösterilir; kaydedilmez, hiçbir yere gönderilmez. Ada kapanınca kamera kapanır.
- **Dosya rafı:** Dosyalar kopyalanmaz; yalnızca yerleri hatırlanır.
- **Pano ekran görüntüleri:** Panoya alınan ekran görüntüleri rafta gösterilebilmesi için `~/Library/Application Support/Adacik/Pano` klasörüne kaydedilir. Bu klasörü istediğin zaman silebilirsin.
- **Takvim:** Takvim sekmesinde izin verirsen bugünün etkinlikleri okunur, yalnızca adada gösterilir ve toplantı hatırlatması için kullanılır. Hiçbir yere gönderilmez.
- **İndirmeler:** Tarayıcıların İndirilenler klasörü için yayınladığı ilerleme bilgisi (dosya adı ve yüzde) okunur. Dosyaların içeriğine bakılmaz.
- **Renk seçici:** Yalnızca senin seçtiğin noktanın rengi alınır ve panoya kopyalanır. Ekran kaydedilmez.
- **Claude Code bağlantısı:** Yalnızca Ayarlar'da "Bağla"ya basınca `~/.claude/settings.json` dosyasına Adacık'ın küçük bir betiğini çağıran "hook" kayıtları eklenir (önce `settings.json.adacik-yedek` adıyla yedek alınır). Betik, ajanın olaylarını (proje klasörünün adı, kullanılan araç ve komut) yalnızca Mac içindeki bir yerel sokete (`~/Library/Application Support/Adacik/agent.sock`, klasörüne yalnızca senin kullanıcın girebilir; soket yalnızca senin kullanıcının çalıştırdığı programlarla konuşur) iletir. İnternete hiçbir şey gönderilmez; olaylar diske yazılmaz. "Kaldır" düğmesi kayıtları siler.
- **İzin istekleri:** Adadan yalnızca senin tıklamanla izin verilir veya reddedilir. Cevaplanmayan istek süre dolunca terminaldeki normal soruya düşer.
- **Kullanım sayacı:** Claude Code'un bu Mac'te tuttuğu kayıtlardan (`~/.claude/projects`) yalnızca token sayıları okunur; konuşma metni gösterilmez, saklanmaz, gönderilmez. Ayarlar'dan kapatılabilir.
- **Mac içi yapay zekâ:** Ekran görüntüsündeki metin Apple'ın Vision çerçevesiyle Mac'te okunur. Pano metni yalnızca "Özetle / Çevir / Düzelt" butonuna bastığında okunur ve Apple Intelligence'ın cihaz içi modeliyle işlenir; internete çıkmaz.
- **Uyanık kal:** Açıkken macOS'a "uyuma" isteği verilir; kapatınca geri alınır.
- **Ayarlar:** macOS'un standart ayar dosyasında (`local.adacik.Adacik`) tutulur.

## İzinler

- **Otomasyon:** Spotify ve Müzik uygulamalarını kontrol etmek için.
- **Kamera:** Yalnızca Ayna butonuna basınca.
- **Bluetooth:** AirPods pil seviyesini göstermek için.
- **Takvim:** Yalnızca takvim sekmesinde "Erişim ver"e basınca.

## Kaldırma

Menü çubuğundaki simgeden "Adacık'tan Çık"a bas, uygulamayı çöpe at. İstersen `~/Library/Application Support/Adacik` klasörünü de sil.
