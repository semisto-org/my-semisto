# v2 : l'annuaire de l'Espace Membre (refonte « forêt comestible »), comme
# l'écran My Semisto `MySemisto::DirectoryController` (#show et #member).
#
# Aucune règle n'est réécrite ici :
#   · l'opt-in EST le filtre (ISC-213) : seuls les membres `visible_in_directory`
#     avec une adresse e-mail apparaissent, tous hubs, triés par nom au niveau
#     requête ; la fiche se résout par le même scope, un opt-out donne 404 ;
#   · réservé aux membres de l'association (`require_asbl_member!`), sauf en
#     prise d'identité, comme la v1 ;
#   · la carte montre la COMMUNE (dernier morceau de la ville), jamais l'adresse ;
#   · la POSITION aussi est celle de la commune, jamais celle du membre
#     (décision Michael, 2026-12 : « au niveau de la commune ») : le centre des
#     membres géolocalisés de l'annuaire qui partagent cette commune, arrondi à
#     PRECISION décimales (~1 km). Les coordonnées précises d'un membre ne
#     quittent jamais le serveur, pas même les siennes dans `moi` ;
#   · compétences populaires, communes, initiales, couleurs et dates sont les
#     helpers de la v1 (`MySemistoHelper`).
# Les liens vers un écran pas encore porté en v2 mènent au portail v1 (/my/…).
class AnnuaireMembres
  include MySemistoHelper

  # Décimales gardées sur une position de commune : 0,01° ≈ 1,1 km en latitude,
  # ~700 m en longitude sous nos latitudes.
  PRECISION = 2

  # Le scope canonique de l'annuaire, SEULE porte d'accès (liste ET fiche).
  def self.scope
    Member.where(visible_in_directory: true).where.not(email: [ nil, "" ]).order(:name)
  end

  # { member_id => [lat, lng] de sa commune }, pour tout l'annuaire : la SEULE
  # source des positions montrées aux autres, en v2 (cette API) comme sur la
  # carte v1 (`MySemistoHelper#my_semisto_map_members_json`).
  def self.positions_communes = allocate.send(:positions_communes)

  # La position qu'un membre a le droit de voir de lui-même sur une carte de
  # l'annuaire : celle de sa commune, sinon la sienne arrondie ; nil sans
  # coordonnées. `positions` évite de recalculer quand on les a déjà.
  def self.position_de(membre, positions = nil)
    return nil if membre.nil? || membre.latitude.blank? || membre.longitude.blank?
    (positions || positions_communes)[membre.id] || allocate.send(:position_arrondie, membre.latitude, membre.longitude)
  end

  attr_reader :member

  def initialize(user, impersonation: false)
    @member = user.member
    @impersonation = impersonation
  end

  def introuvable? = member.nil?

  def autorise? = @impersonation || member.asbl_member?

  def as_json(*)
    membres = self.class.scope.with_attached_avatar_image.to_a
    {
      stats: { membres: membres.size, communes: my_semisto_communes_count(membres) },
      invitation_annuaire: !@impersonation && member.directory_invite?,
      moi: {
        id: member.id,
        commune: my_semisto_commune(member.city),
        position: member.located? ? self.class.position_de(member, positions_communes) : nil
      },
      populaires: my_semisto_popular_skills(membres).map { |libelle, nombre, cle| { libelle:, nombre:, cle: } },
      membres: membres.map { carte(_1) }
    }
  end

  # La fiche d'un membre de l'annuaire, nil s'il n'y figure pas.
  def fiche(id)
    m = self.class.scope.find_by(id: id)
    return nil if m.nil?

    carte(m).merge(
      bio_html: m.bio.present? ? m.bio_html.to_s : nil,
      email: m.email,
      telephone: m.phone.presence,
      tel: m.phone.present? ? m.phone.delete(" ") : nil,
      linkedin: lien_web(m.linkedin_url),
      # Les activités Academy que CE membre a suivies (inscriptions, tous hubs),
      # pas l'union des accès : la règle de la v1 (retour Michael 2026-07-11).
      activites: MySemisto::AccessibleActivities.for(m).participations.map do |a|
        { id: a.id, nom: a.name, dates: my_semisto_date_range(a.academy_first_day, a.academy_last_day), couleur: my_semisto_training_type_color(a) }
      end,
      # Payer ce membre depuis sa fiche, si les deux ont un portefeuille ouvert dans le même hub.
      semos: Semos::Transfer.recipient?(member, m)
    )
  end

  private

  # Les helpers v1 parlent `t` et `l` comme une vue.
  def t(...) = I18n.t(...)
  def l(...) = I18n.l(...)
  def lien_web(url) = UrlWeb.sure(url)

  def carte(m)
    competences = Array(m.expertise).filter_map { _1.to_s.strip.presence }
    {
      id: m.id,
      nom: m.name,
      lettre: my_semisto_directory_letter(m),
      ville: m.city.presence,
      commune: my_semisto_commune(m.city),
      bio: m.bio.present? ? m.bio_text : nil,
      competences: competences,
      couleur: my_semisto_avatar_color(m),
      initiales: my_semisto_initials(m),
      avatar_url: m.avatar_image.attached? ? Rails.application.routes.url_helpers.rails_blob_path(m.avatar_image, only_path: true) : nil,
      # La carte : membres géolocalisés seulement (opt-in par construction), à
      # la position de leur COMMUNE, jamais la leur.
      position: positions_communes[m.id]
    }
  end

  # { member_id => [lat, lng] de sa commune } pour chaque membre géolocalisé de
  # l'annuaire. Une commune se reconnaît à son nom (casse et accents ignorés,
  # comme le compteur de communes) ; sans ville, à sa position arrondie. Sa
  # position est la moyenne de celles de ses membres, puis arrondie : le plus
  # souvent la ville géocodée elle-même (`Member#geocode_city`), et jamais un
  # point posé à la main dans le profil.
  def positions_communes
    @positions_communes ||= begin
      lignes = self.class.scope.where.not(latitude: nil).where.not(longitude: nil).pluck(:id, :city, :latitude, :longitude)
      lignes.group_by { |_id, city, lat, lng| cle_de_commune(city, lat, lng) }.each_with_object({}) do |(_cle, groupe), positions|
        centre = position_arrondie(groupe.sum { _1[2].to_f } / groupe.size, groupe.sum { _1[3].to_f } / groupe.size)
        groupe.each { |id, *| positions[id] = centre }
      end
    end
  end

  def cle_de_commune(city, lat, lng)
    commune = my_semisto_commune(city)
    commune ? "c:#{I18n.transliterate(commune).downcase}" : "p:#{position_arrondie(lat, lng).join(",")}"
  end

  def position_arrondie(lat, lng) = [ lat.to_f.round(PRECISION), lng.to_f.round(PRECISION) ]
end
