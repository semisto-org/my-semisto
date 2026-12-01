require "test_helper"

# Bouton WhatsApp d'Academy (My Semisto) : il doit viser le numéro d'Academy,
# +32 490 46 76 69 — et plus celui des 4 Sources hérité du legacy.
class MySemistoWhatsappHelperTest < ActionView::TestCase
  include MySemistoHelper

  test "le lien vise le numéro d'Academy avec le message pré-rempli" do
    url = my_semisto_whatsapp_url("Bonjour, une question sur « Taille & greffe »")
    assert url.start_with?("https://wa.me/32490467669?text="), url
    assert_includes url, ERB::Util.url_encode("« Taille & greffe »")
    refute_includes url, "32470123456"
  end
end
