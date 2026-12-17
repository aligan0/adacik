# Üçüncü taraf bileşenler

Adacık'ın kaynak kodunun tamamı bu proje için yazılmıştır. Başka bir projeden kopyalanmış veya türetilmiş kod, harici kütüphane, yazı tipi, animasyon ya da görsel içermez. Yalnızca macOS'un kendi sistem çerçeveleri (AppKit, SwiftUI, AVFoundation, AudioToolbox, CoreAudio, CoreMediaIO, CoreWLAN, EventKit, FoundationModels, IOKit, Network, ServiceManagement, Vision, Combine) kullanılır. Apple'ın gizli (private) API'leri kullanılmaz.

Uygulama içi arayüzde macOS'un sistem simgeleri (SF Symbols), Apple'ın izin verdiği şekilde, yalnızca arayüz öğesi olarak kullanılır.

## Kullanılan çevrimiçi hizmetler

| Hizmet | Ne için | Not |
|---|---|---|
| [LRCLIB](https://lrclib.net) | Senkron şarkı sözleri (isteğe bağlı, varsayılan kapalı) | Anahtar gerektirmeyen açık API. Uygulama kendini User-Agent ile tanıtır ve HTTP 429'da bekler. |
| Spotify kapak sunucusu | Çalan şarkının kapak görseli | Adres, Spotify uygulamasının kendisi tarafından verilir. |

## Birlikte çalışılan araçlar

Adacık, Claude Code'un (Anthropic) ve Codex'in (OpenAI) belgelenmiş "hook" / "notify" özelliklerini kullanır. Bu araçların kodunu içermez, onlarla bir bağlantısı yoktur; adları yalnızca uyumluluğu belirtmek için geçer.
