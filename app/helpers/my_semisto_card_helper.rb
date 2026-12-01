# 2026-11-04 — la carte de membre animée (refonte « forêt comestible »). Les
# petits gestes de présentation ; la lecture des données vit dans
# `MySemisto::MemberCard`.
module MySemistoCardHelper
  def my_semisto_card_plant_image(plant)
    plant = MySemisto::MemberCard::PLANTS.first unless MySemisto::MemberCard::PLANTS.include?(plant)
    plant == "foret" ? "my_semisto/foret-comestible.webp" : "my_semisto/#{plant}.webp"
  end

  # Le QR du verso, en SVG, à la couleur du texte (`currentColor`).
  def my_semisto_card_qr(url)
    svg = RQRCode::QRCode.new(url).as_svg(module_size: 4, use_path: true, viewbox: true, standalone: true, color: "000")
    svg = svg.sub(/\A<\?xml[^>]*\?>/, "").sub("<svg ", %(<svg class="mc-qr" role="img" aria-label="#{ERB::Util.h(t("my_semisto.card.qr_aria"))}" ))
    svg.gsub(/fill="#000(000)?"/, 'fill="currentColor"').html_safe # rubocop:disable Rails/OutputSafety
  end

  # L'adresse de la fiche du membre dans l'annuaire, en entier (le QR se scanne
  # depuis un autre téléphone).
  def my_semisto_card_profile_url(member)
    "#{request.base_url}#{my_semisto_path("/directory/#{member.id}")}"
  end
end
