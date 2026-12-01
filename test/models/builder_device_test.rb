require "test_helper"

# ISC-1141 (#1182) — l'appareil, en une ligne lisible.
#
# Cinq chaînes d'`user_agent` RÉELLES, copiées telles quelles. Le piège de ce
# parseur est l'ordre des tests : Chrome se réclame de Safari, Edge se réclame
# de Chrome ET de Safari, Chrome sur iOS s'appelle `CriOS`. Les deux premiers
# bancs ci-dessous tomberaient au premier ordre naïf.
class BuilderDeviceTest < ActiveSupport::TestCase
  CHROME_MAC = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 " \
               "(KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36".freeze
  SAFARI_IOS = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 " \
               "(KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1".freeze
  SAFARI_MAC = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 " \
               "(KHTML, like Gecko) Version/17.4 Safari/605.1.15".freeze
  FIREFOX_WINDOWS = "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:127.0) Gecko/20100101 Firefox/127.0".freeze
  CHROME_ANDROID = "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 " \
                   "(KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36".freeze

  test "les cinq appareils courants se disent en français, avec leur taille" do
    assert_equal "Chrome sur Mac · 1440×900", BuilderDevice.describe(CHROME_MAC, "1440×900")
    assert_equal "Safari sur iPhone · 390×844", BuilderDevice.describe(SAFARI_IOS, "390×844")
    assert_equal "Safari sur Mac · 1680×1050", BuilderDevice.describe(SAFARI_MAC, "1680×1050")
    assert_equal "Firefox sur Windows · 1920×1080", BuilderDevice.describe(FIREFOX_WINDOWS, "1920×1080")
    assert_equal "Chrome sur Android · 412×915", BuilderDevice.describe(CHROME_ANDROID, "412×915")
  end

  test "Edge n'est pas Chrome, même s'il en porte le nom" do
    edge = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) " \
           "Chrome/126.0.0.0 Safari/537.36 Edg/126.0.0.0"
    assert_equal "Edge sur Windows · 1512×982", BuilderDevice.describe(edge, "1512×982")
  end

  test "ce qu'on ne sait pas ne s'invente pas" do
    assert_nil BuilderDevice.describe(nil, nil)
    assert_nil BuilderDevice.describe("", "")
    # Un agent inconnu (un script, un robot) : il reste la taille, si on l'a.
    assert_equal "1024×768", BuilderDevice.describe("curl/8.7.1", "1024×768")
    # Et un navigateur connu sans taille reste dicible.
    assert_equal "Chrome sur Mac", BuilderDevice.describe(CHROME_MAC, nil)
  end
end
