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
- **Ayarlar:** macOS'un standart ayar dosyasında (`local.adacik.Adacik`) tutulur.

## İzinler

- **Otomasyon:** Spotify ve Müzik uygulamalarını kontrol etmek için.
- **Kamera:** Yalnızca Ayna butonuna basınca.
- **Bluetooth:** AirPods pil seviyesini göstermek için.

## Kaldırma

Menü çubuğundaki simgeden "Adacık'tan Çık"a bas, uygulamayı çöpe at. İstersen `~/Library/Application Support/Adacik` klasörünü de sil.
