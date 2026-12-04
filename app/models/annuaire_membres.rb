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
#   · compétences populaires, communes, initiales, couleurs et dates sont les
#     helpers de la v1 (`MySemistoHelper`).
# Les liens vers un écran pas encore porté en v2 mènent au portail v1 (/my/…).
class AnnuaireMembres
  include MySemistoHelper

  # Le scope canonique de l'annuaire, SEULE porte d'accès (liste ET fiche).
  def self.scope
    Member.where(visible_in_directory: true).where.not(email: [ nil, "" ]).order(:name)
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
        position: member.located? ? [ member.latitude.to_f, member.longitude.to_f ] : nil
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
      # La carte : membres géolocalisés seulement (opt-in par construction).
      position: m.latitude.present? && m.longitude.present? ? [ m.latitude.to_f, m.longitude.to_f ] : nil
    }
  end
end
