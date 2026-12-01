# RÈGLE MÉTIER (Michael, 2026-08-13) — « Un client du Design Labs devient en
# réalité membre pour un an à titre gratuit à dater de l'émission de sa première
# facture. »
#
# Elle vivait dans la tête de l'équipe ; elle vit désormais dans le système. Ce
# qui la déclenche : une RECETTE d'un projet design qui sort du brouillon —
# c'est le geste par lequel l'équipe dit « c'est facturé ». Terranova n'émet pas
# la facture légale (elle vit chez Billit, cf. ISC-223) ; ce qu'il tient de
# certain, c'est la pièce comptable et sa date. C'est donc elle qui fait foi, et
# c'est SA date qui devient le premier jour de l'année offerte.
#
# Trois raisons de l'automatiser plutôt que de la laisser à la main :
#   1. l'oubli est silencieux — un client qui devait être membre et ne l'est pas
#      ne s'en plaint pas, il ne sait simplement pas qu'il avait droit à quelque
#      chose (et il perd l'accès à sa page dès la fin du chantier) ;
#   2. la date est celle de la facture, pas celle où l'on y pense ;
#   3. l'année offerte doit se DISTINGUER d'une cotisation payée quand viendra
#      le renouvellement (#413) : d'où sa source propre, `offered_design_client`.
#
# Idempotente : un client déjà membre du hub n'est pas ré-adhéré (sa cotisation
# en cours n'est pas écrasée), et rejouer un import ne crée rien.
class DesignClientMembership
  DURATION = 1.year

  # Le hub, la structure et la date viennent de la PIÈCE : on adhère à l'ASBL
  # qui a facturé, le jour où elle a facturé.
  def self.grant_from_revenue!(revenue, send_welcome: true)
    return [] unless eligible?(revenue)

    design_projects(revenue).flat_map { holders(_1) }.uniq.filter_map do |contact|
      grant!(contact: contact, hub: revenue.hub, structure: revenue.structure,
             on: revenue.date || Date.current, send_welcome: send_welcome)
    end
  end

  # Une recette FACTURÉE (hors brouillon) ventilée sur au moins un projet design.
  # Un brouillon n'est pas une facture : c'est une intention, et on n'adhère
  # personne sur une intention.
  def self.eligible?(revenue)
    revenue.status != "draft" && revenue.hub_id.present? && design_projects(revenue).any?
  end

  # Depuis le 2026-09-28, une recette se ventile sur PLUSIEURS projets
  # (RevenueAllocation) : tous ses projets design comptent, pas seulement le
  # miroir `project_id`. Une pièce pas encore enregistrée n'a que le miroir.
  def self.design_projects(revenue)
    ids = (revenue.id ? RevenueAllocation.where(revenue_id: revenue.id).pluck(:project_id) : []) | [ revenue.project_id ].compact
    ids.empty? ? [] : Project.where(id: ids, kind: "design").to_a
  end

  def self.holders(project)
    ProjectHolder.where(project_id: project.id).includes(contact: :member)
                 .filter_map(&:contact).select { |contact| contact.email.present? }
  end

  # L'adhésion elle-même. Retourne l'enrollment créé, ou nil si le contact est
  # déjà membre de ce hub — le cas d'un membre de l'association qui fait dessiner
  # son jardin, où il n'y a rien à offrir.
  def self.grant!(contact:, hub:, structure:, on:, send_welcome: true)
    member = Member.for_email!(contact.email, name: contact.display_name)
    return nil if member.member_enrollments.exists?(hub: hub)

    enrollment = ActiveRecord::Base.transaction do
      contact.update!(member: member) if contact.member_id.nil?
      e = hub.member_enrollments.create!(member: member, membership_type: "adherent",
                                         joined_on: on, structure: structure)
      e.membership_fees.create!(
        hub: hub, structure: structure, source: "offered_design_client",
        status: "paid", paid_at: Time.current, amount_cents: 0,
        starts_on: on, ends_on: on + DURATION - 1.day
      )
      e
    end
    MembershipMailer.welcome(enrollment).deliver_later if send_welcome
    enrollment
  end
end
