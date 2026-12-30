# v2 : les MEMBRES de l'ASBL du hub en React (`/app/administration/members`),
# tels que l'écran v1 `Administratio::MembersController#index` les compose :
# toutes les adhésions du hub (la structure de la barre si elle est choisie),
# triées par nom, filtrées par type et par statut de cotisation (mêmes noms de
# paramètres que la v1), les cotisations à régler totalisées en pied, et les
# colonnes choisies par la personne (table « members »), les demandes
# « devenir effectif » et, pour un admin, les envois groupés (A17). Lecture pure.
class Administratio::MembresVue
  TABLE = "members".freeze
  D = Administratio::DepensesVue
  CHEMINS = Rails.application.routes.url_helpers

  attr_reader :hub, :user, :structure, :type, :cotisation

  def initialize(hub:, user:, structure:, type: nil, cotisation: nil)
    @hub, @user, @structure = hub, user, structure
    @type = type.presence_in(MemberEnrollment::MEMBERSHIP_TYPES)
    @cotisation = cotisation.presence_in(MemberEnrollment::FEE_STATUSES)
  end

  def as_json(*)
    portee = hub.member_enrollments.includes({ member: :secondary_emails }, :membership_fees, :membership_type_changes)
    portee = portee.where(structure_id: structure.id) if structure
    filtre = type ? portee.where(membership_type: type) : portee
    lignes = filtre.sort_by { |e| e.member.name.to_s.downcase }
    lignes = lignes.select { |e| e.fee_status.to_s == cotisation } if cotisation
    comptes = User.where(member_id: lignes.map(&:member_id)).pluck(:member_id).to_set
    {
      colonnes: D.colonnes_json(Administratio::TableColumns.for(user, TABLE), TABLE),
      filtres: { membership_type: type, fee_status: cotisation },
      compteurs: {
        types: hub.member_enrollments.group(:membership_type).count,
        cotisations: MemberEnrollment.fee_status_counts(hub.member_enrollments)
      },
      lignes: lignes.map { |e| self.class.ligne(e, comptes.include?(e.member_id)) },
      total: lignes.size,
      totaux: { fee_due: lignes.sum { |e| self.class.a_regler(e)&.amount_cents.to_i } },
      aucun: !hub.member_enrollments.exists?,
      options: self.class.options,
      admin: admin?,
      demandes: demandes,
      prochaine_ag: GeneralAssembly.next_for(hub)&.held_on&.iso8601,
      envois: admin? ? envois : nil,
      liens: {
        nouveau: Administratio::LiensReact.vers("members", piece: "nouveau"),
        promouvoir: "#{V2}/promote",
        bareme: "#{V2}/fee-scale"
      }
    }
  end

  V2 = "/app/administration/members".freeze

  def admin? = defined?(@admin) ? @admin : (@admin = hub.memberships.exists?(user_id: user.id, role: "admin"))

  # A17 : les demandes « devenir effectif » en attente (le bandeau v1), pour
  # tout le hub ; seul un admin les décide (`admin`).
  def demandes
    hub.effectif_requests.pending.includes(member_enrollment: :member).order(:created_at).map do |r|
      { id: r.id, nom: self.class.nom(r.member_enrollment.member), demandee_le: r.created_at.to_date.iso8601, motivation: r.motivation.presence }
    end
  end

  # A17 : les envois groupés et combien chacun toucherait aujourd'hui, lus
  # aux mêmes règles que l'envoi (`MembershipFeeCampaign#cibles`,
  # `OfferedMembershipConversion`) : le nombre annoncé est celui qui partirait.
  def envois
    conversion = OfferedMembershipConversion.new(hub)
    {
      campagne: { jusqu_au: MembershipFeeCampaign::PERIOD_END.iso8601, nombre: MembershipFeeCampaign.new(hub).cibles.size },
      valeur: conversion.value_pending.size,
      invitation: conversion.invitation_ready.size,
      invitation_en_attente: conversion.invitation_waiting.size
    }
  end

  def self.options
    {
      types: MemberEnrollment::MEMBERSHIP_TYPES.map { |t| { cle: t, libelle: libelle_type(t) } },
      cotisations: MemberEnrollment::FEE_STATUSES.map { |s| { cle: s, libelle: I18n.t("administratio.members.fee_status_filter.#{s}") } },
      sorties: MemberEnrollment::LEAVE_REASONS.map { |r| { cle: r, libelle: raison(r) } }
    }
  end

  def self.libelle_type(type) = I18n.t("administratio.members.type_label.#{type}", default: type.to_s.humanize)
  def self.raison(reason) = reason && I18n.t("administratio.governance.register_pdf.reasons.#{reason}")
  def self.nom(member) = member.name.presence || member.email

  # La cotisation à régler (la plus ancienne `pending`), sur les cotisations déjà chargées.
  def self.a_regler(e) = e.membership_fees.select { |f| f.status == "pending" }.min_by { |f| [ f.starts_on, f.id ] }

  # Le statut de cotisation, tel que la pastille v1 le dit (« En ordre jusqu'au … »).
  def self.cotisation(e)
    statut = e.fee_status.to_s
    libelle = if %w[current offered].include?(statut)
      I18n.t("administratio.members.fee_status_label.#{statut}", date: I18n.l(e.membership_fees.select { |f| f.status == "paid" }.map(&:ends_on).max, format: "%-d %b %Y"))
    else
      I18n.t("administratio.members.fee_status_label.#{statut}")
    end
    { cle: statut, libelle: libelle }
  end

  # Le suivi de la cotisation (v1 `_rangee`) : « demande envoyée le » seulement
  # si l'e-mail est vraiment parti, sinon le dernier paiement réel ; le rappel.
  def self.suivi(e)
    attente = a_regler(e)
    payee = e.membership_fees.select { |f| f.status == "paid" && f.source.to_s.start_with?("paid") && f.paid_at }.max_by(&:paid_at)
    {
      demande_le: attente&.requested_at&.to_date&.iso8601,
      payee_le: (attente&.requested_at ? nil : payee&.paid_at&.to_date&.iso8601),
      rappel_le: attente&.reminded_at&.to_date&.iso8601
    }
  end

  def self.ligne(e, compte)
    m = e.member
    adresse = m.address.to_s
    attente = a_regler(e)
    {
      id: e.id,
      member: nom(m),
      autres_adresses: m.secondary_emails.count(&:confirmed?),
      email: m.email,
      type: { cle: e.membership_type, libelle: libelle_type(e.membership_type) },
      joined_on: e.joined_on&.iso8601,
      effectif_since: e.effectif_since&.iso8601,
      fee: cotisation(e).merge(suivi(e)),
      fee_due: attente&.amount_cents,
      account: compte,
      address: adresse.presence,
      address_multiligne: adresse.include?("\n"),
      left_on: e.left_on&.iso8601,
      valeurs: { joined_on: e.joined_on&.iso8601, address: adresse }
    }
  end
end
