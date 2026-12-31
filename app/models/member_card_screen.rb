# v2 : « Ma carte de membre », ce que rend l'écran My Semisto
# `MySemisto::MemberCardController#show`. Les données viennent toutes de
# `MySemisto::MemberCard` (adhésions, cotisation, herbier et badges) ; les
# réglages « À ton image » sont les colonnes `card_*` du membre, validées par
# le modèle. Le QR du verso n'existe que si le membre figure dans l'annuaire,
# et mène à sa fiche du portail, comme en v1. Le nombre de Semos ne se montre
# que si son portefeuille est ouvert (`my_semisto_semos_open?` de la v1).
class MemberCardScreen
  include MySemistoHelper

  attr_reader :member

  def initialize(member, directory_url:, impersonation: false, today: Date.current)
    @member = member
    @directory_url = directory_url
    @impersonation = impersonation
    @card = MySemisto::MemberCard.new(member, today: today)
  end

  def as_json(*)
    since = @card.since
    valid_until = @card.valid_until
    {
      name: member.name,
      initials: my_semisto_initials(member),
      color: my_semisto_avatar_color(member),
      avatar_url: avatar_url,
      plant: member.card_plant,
      fruit: member.card_fruit,
      sentence: member.card_phrase,
      show_stamps: member.card_show_stamps?,
      show_semos: member.card_show_semos?,
      status: t(@card.effectif? ? "my_semisto.card.effectif" : "my_semisto.card.adherent"),
      since: since ? t("my_semisto.card.since", year: since.year) : nil,
      number: t("my_semisto.card.number", number: @card.number),
      hubs: @card.hubs.map(&:name),
      valid: valid_until ? t("my_semisto.card.back.valid_until", date: l(valid_until, format: "%-d %B %Y")) : t("my_semisto.card.back.fee_to_settle"),
      semos: semos,
      qr_svg: member.visible_in_directory? ? qr_svg : nil,
      stamps: @card.stamps.map { { pole: _1.pole.to_s, label: _1.label } },
      choices: {
        plants: MySemisto::MemberCard::PLANTS.map { { key: _1, label: t("my_semisto.card.plants.#{_1}") } },
        fruits: MySemisto::MemberCard::FRUITS.map { { key: _1, label: t("my_semisto.card.fruits.#{_1}") } },
        max_sentence: MySemisto::MemberCard::MAX_SENTENCE
      },
      can_edit: !@impersonation
    }
  end

  private

  def t(...) = I18n.t(...)
  def l(...) = I18n.l(...)

  def avatar_url
    return nil unless member.avatar_image.attached?
    Rails.application.routes.url_helpers.rails_blob_path(member.avatar_image, only_path: true)
  end

  def semos
    return nil unless Semos::Wallet.hub_for(member).present?
    cents = @card.semos_cents
    cents.nil? ? nil : Semos.amount(cents)
  end

  # Le QR du verso, en SVG à la couleur du texte : le helper de la v1, vers
  # la fiche de l'annuaire du portail, en entier (il se scanne d'un autre
  # téléphone) : l'adresse vient du contrôleur, qui connaît l'hôte.
  def qr_svg
    svg = RQRCode::QRCode.new(@directory_url).as_svg(module_size: 4, use_path: true, viewbox: true, standalone: true, color: "000")
    svg = svg.sub(/\A<\?xml[^>]*\?>/, "").sub("<svg ", %(<svg class="mc-qr" role="img" aria-label="#{ERB::Util.h(t("my_semisto.card.qr_aria"))}" ))
    svg.gsub(/fill="#000(000)?"/, 'fill="currentColor"')
  end
end
