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
#     (décision Michael, 2026-12 : « au niveau de la commune ») : le point de
#     la commune géocodée sur son seul NOM (`CommunePosition`), arrondi à
#     PRECISION décimales. Les coordonnées d'un membre n'entrent jamais dans le
#     calcul ni dans la réponse, pas même les siennes dans `me` ; sans commune
#     connue, pas d'épingle ;
#   · `municipality_key` : le nom de la commune normalisé par le serveur, seule clé
#     de regroupement des deux cartes (v1 et v2) ;
#   · compétences populaires, communes, initiales, couleurs et dates sont les
#     helpers de la v1 (`MySemistoHelper`).
# Les liens vers un écran pas encore porté en v2 mènent au portail v1 (/my/…).
class MemberDirectory
  include MySemistoHelper

  PRECISION = CommunePosition::PRECISION

  # Le scope canonique de l'annuaire, SEULE porte d'accès (liste ET fiche).
  def self.scope
    Member.where(visible_in_directory: true).where.not(email: [ nil, "" ]).order(:name)
  end

  # { member_id => [lat, lng] de sa commune }, pour tout l'annuaire : la SEULE
  # source des positions montrées aux autres, en v2 (cette API) comme sur la
  # carte v1 (`MySemistoHelper#my_semisto_map_members_json`).
  def self.municipality_positions = allocate.send(:municipality_positions)

  # La position d'un membre sur une carte de l'annuaire, la sienne comprise :
  # celle de sa commune, nil sans commune connue. `positions` évite de
  # recalculer quand on les a déjà (un membre hors de l'annuaire n'y est pas).
  def self.position_of(member, positions = nil)
    return nil if member.nil?
    positions&.[](member.id) || CommunePosition.point_for_city(member.city)
  end

  attr_reader :member

  def initialize(user, impersonation: false)
    @member = MemberActor.of(user)
    @impersonation = impersonation
  end

  def missing_record? = member.nil?

  def allowed_member? = @impersonation || member.asbl_member?

  def as_json(*)
    members = self.class.scope.with_attached_avatar_image.to_a
    {
      stats: { members: members.size, municipalities: my_semisto_municipalities_count(members) },
      directory_invitation: !@impersonation && member.directory_invite?,
      me: {
        id: member.id,
        municipality: my_semisto_municipality(member.city),
        municipality_key: CommunePosition.key_for_city(member.city),
        position: self.class.position_of(member, municipality_positions)
      },
      popular: my_semisto_popular_skills(members).map { |label, number, key| { label: label, number: number, key: key } },
      members: members.map { card(_1) }
    }
  end

  # La fiche d'un membre de l'annuaire, nil s'il n'y figure pas.
  def record_sheet(id)
    m = self.class.scope.find_by(id: id)
    return nil if m.nil?

    card(m).merge(
      bio_html: m.bio.present? ? m.bio_html.to_s : nil,
      email: m.email,
      phone: m.phone.presence,
      dialable: m.phone.present? ? m.phone.delete(" ") : nil,
      linkedin: web_link(m.linkedin_url),
      # Les activités Academy que CE membre a suivies (inscriptions, tous hubs),
      # pas l'union des accès : la règle de la v1 (retour Michael 2026-07-11).
      activities: MySemisto::AccessibleActivities.for(m).participations.map do |a|
        { id: a.id, name: a.name, dates: my_semisto_date_range(a.academy_first_day, a.academy_last_day), color: my_semisto_training_type_color(a) }
      end,
      # Payer ce membre depuis sa fiche, si les deux ont un portefeuille ouvert dans le même hub.
      semos: Semos::Transfer.recipient?(member, m)
    )
  end

  private

  # Les helpers v1 parlent `t` et `l` comme une vue.
  def t(...) = I18n.t(...)
  def l(...) = I18n.l(...)
  def web_link(url) = UrlWeb.sure(url)

  def card(m)
    skills = Array(m.expertise).filter_map { _1.to_s.strip.presence }
    {
      id: m.id,
      name: m.name,
      letter: my_semisto_directory_letter(m),
      city: m.city.presence,
      municipality: my_semisto_municipality(m.city),
      municipality_key: CommunePosition.key_for_city(m.city),
      bio: m.bio.present? ? m.bio_text : nil,
      skills: skills,
      color: my_semisto_avatar_color(m),
      initials: my_semisto_initials(m),
      avatar_url: m.avatar_image.attached? ? Rails.application.routes.url_helpers.rails_blob_path(m.avatar_image, only_path: true) : nil,
      # La carte : à la position de leur COMMUNE (opt-in par construction),
      # jamais la leur ; sans commune connue, pas d'épingle.
      position: municipality_positions[m.id]
    }
  end

  # { member_id => [lat, lng] de sa commune } pour chaque membre de l'annuaire
  # dont la commune est connue. Le point vient du seul NOM de la commune
  # (`CommunePosition`, géocodé hors requête), jamais des coordonnées d'un
  # membre : ni moyenne, ni repli sur sa position, ni clé tirée de ses
  # coordonnées. Sans ville, ou commune que Nominatim n'a pas trouvée : pas
  # d'épingle.
  def municipality_positions
    @municipality_positions ||= begin
      rows = self.class.scope.where.not(city: [ nil, "" ]).pluck(:id, :city)
      points = CommunePosition.points_for_cities(rows.map(&:last))
      rows.each_with_object({}) do |(id, city), positions|
        point = points[CommunePosition.key_for_city(city)]
        positions[id] = point if point
      end
    end
  end
end
