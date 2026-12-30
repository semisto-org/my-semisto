# v2 : LA SESSION DU PORTAIL, VUE DE L'API. Une personne entrée par le lien
# magique de My Semisto (cookie `my_semisto_session`, sujet = une fiche `Member`,
# parfois sans `User`) ouvre l'app React sous /app. Cet objet joue, pour ses
# requêtes, le rôle que `SessionApiToken` joue pour une session d'équipe : il
# répond aux mêmes questions pour que l'API n'ait pas à savoir d'où vient la
# requête. Mais il ne porte AUCUN droit d'équipe :
#
# - `user` est toujours nil : on n'élève JAMAIS un membre en `User`, même quand
#   sa fiche en a un (cette session-ci n'a pas prouvé qu'elle l'est) ;
# - `scopes` est vide, `scope?` ne dit oui à rien : aucune lentille d'équipe
#   (projets, Academy, Administratif, réglages) ne s'ouvre ;
# - l'API ne le laisse entrer que dans les contrôleurs qui se déclarent pour
#   l'espace membre (`serves_member_session!`) ; tout le reste répond 403
#   `member_session_only`.
#
# Une session du portail ouverte par prise d'identité (`impersonation?`) est en
# lecture seule : les gestes « au nom de » sont refusés (`impersonation_refused`).
class MemberApiToken
  # Screens open to a portal session: the single home `/app`, member depth under
  # `/app/member/…`, Semos, marketplace and news of the month. Never a team lens.
  ECRANS = %w[member semos marketplace news].freeze

  # `/app`, `/app/member/missions` → true ; `/app/projects` → false.
  def self.ecran?(path)
    premier = path.to_s.delete_prefix("/app").split("/").reject(&:blank?).first
    premier.nil? || ECRANS.include?(premier)
  end

  attr_reader :member

  def initialize(member, impersonation: false)
    @member = member
    @impersonation = impersonation
  end

  def self.from_cookies(cookies)
    id = cookies.signed[MySemistoSessionCookies::SESSION_COOKIE]
    return if id.blank?

    member = Member.find_by(id: id)
    return unless member

    impersonation = cookies.signed[MySemistoSessionCookies::IMPERSONATION_COOKIE].present?
    # Même porte que le portail (`MySemisto::BaseController#require_member!`),
    # lue À CHAQUE REQUÊTE : une adhésion retirée ferme l'API aussitôt.
    return unless impersonation || member.portal_reachable?

    new(member, impersonation: impersonation)
  end

  def impersonation? = @impersonation
  def user = nil
  def name = "Session du portail"
  def scopes = [].freeze
  def hub_id = nil
  def carries?(_scope) = false
  def scope?(_scope, _hub = nil) = false
  def effective_scopes(_hub = nil) = []

  # Les hubs où la fiche a une adhésion : la seule matière dont on tire un hub
  # courant. Jamais ceux d'un `User` éventuel.
  def hubs = Hub.where(id: member.member_enrollments.select(:hub_id))
end
