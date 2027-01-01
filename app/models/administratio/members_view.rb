# v2 : les MEMBRES de l'ASBL du hub en React (`/app/administration/members`),
# tels que l'écran v1 `Administratio::MembersController#index` les compose :
# toutes les adhésions du hub (la structure de la barre si elle est choisie),
# triées par nom, filtrées par type et par statut de cotisation (mêmes noms de
# paramètres que la v1), les cotisations à régler totalisées en pied, et les
# colonnes choisies par la personne (table « members »), les demandes
# « devenir effectif » et, pour un admin, les envois groupés (A17). Lecture pure.
class Administratio::MembersView
  TABLE = "members".freeze
  D = Administratio::ExpensesView
  PATHS = Rails.application.routes.url_helpers

  attr_reader :hub, :user, :structure, :type, :membership_fee

  def initialize(hub:, user:, structure:, type: nil, membership_fee: nil)
    @hub, @user, @structure = hub, user, structure
    @type = type.presence_in(MemberEnrollment::MEMBERSHIP_TYPES)
    @membership_fee = membership_fee.presence_in(MemberEnrollment::FEE_STATUSES)
  end

  def as_json(*)
    reach = hub.member_enrollments.includes({ member: :secondary_emails }, :membership_fees, :membership_type_changes)
    reach = reach.where(structure_id: structure.id) if structure
    filter = type ? reach.where(membership_type: type) : reach
    rows = filter.sort_by { |e| e.member.name.to_s.downcase }
    rows = rows.select { |e| e.fee_status.to_s == membership_fee } if membership_fee
    accounts = User.where(member_id: rows.map(&:member_id)).pluck(:member_id).to_set
    {
      columns: D.columns_json(Administratio::TableColumns.for(user, TABLE), TABLE),
      filters: { membership_type: type, fee_status: membership_fee },
      counts: {
        types: hub.member_enrollments.group(:membership_type).count,
        membership_fees: MemberEnrollment.fee_status_counts(hub.member_enrollments)
      },
      rows: rows.map { |e| self.class.row(e, accounts.include?(e.member_id)) },
      total: rows.size,
      totals: { fee_due: rows.sum { |e| self.class.to_settle(e)&.amount_cents.to_i } },
      none: !hub.member_enrollments.exists?,
      options: self.class.options,
      admin: admin?,
      requests: requests,
      next_ag: GeneralAssembly.next_for(hub)&.held_on&.iso8601,
      sendings: admin? ? sendings : nil,
      links: {
        new_item: Administratio::ReactLinks.to("members", record: "new"),
        promote: "#{V2}/promote",
        fee_scale: "#{V2}/fee-scale"
      }
    }
  end

  V2 = "/app/administration/members".freeze

  def admin? = defined?(@admin) ? @admin : (@admin = hub.memberships.exists?(user_id: user.id, role: "admin"))

  # A17 : les demandes « devenir effectif » en attente (le bandeau v1), pour
  # tout le hub ; seul un admin les décide (`admin`).
  def requests
    hub.full_member_requests.pending.includes(member_enrollment: :member).order(:created_at).map do |r|
      { id: r.id, name: self.class.display_name(r.member_enrollment.member), requested_on: r.created_at.to_date.iso8601, motivation: r.motivation.presence }
    end
  end

  # A17 : les envois groupés et combien chacun toucherait aujourd'hui, lus
  # aux mêmes règles que l'envoi (`MembershipFeeCampaign#cibles`,
  # `OfferedMembershipConversion`) : le nombre annoncé est celui qui partirait.
  def sendings
    conversion = OfferedMembershipConversion.new(hub)
    {
      # nil une fois l'année de la campagne finie : rien à proposer.
      campagne: ({ until_date: MembershipFeeCampaign::PERIOD_END.iso8601, number: MembershipFeeCampaign.new(hub).targets.size } unless MembershipFeeCampaign.over?),
      value: conversion.value_pending.size,
      invitation: conversion.invitation_ready.size,
      invitation_pending: conversion.invitation_waiting.size
    }
  end

  def self.options
    {
      types: MemberEnrollment::MEMBERSHIP_TYPES.map { |t| { key: t, label: type_label(t) } },
      membership_fees: MemberEnrollment::FEE_STATUSES.map { |s| { key: s, label: I18n.t("administratio.members.fee_status_filter.#{s}") } },
      exits: MemberEnrollment::LEAVE_REASONS.map { |r| { key: r, label: reason(r) } }
    }
  end

  def self.type_label(type) = I18n.t("administratio.members.type_label.#{type}", default: type.to_s.humanize)
  def self.reason(reason) = reason && I18n.t("administratio.governance.register_pdf.reasons.#{reason}")
  def self.display_name(member) = member.name.presence || member.email

  # La cotisation à régler (la plus ancienne `pending`), sur les cotisations déjà chargées.
  def self.to_settle(e) = e.membership_fees.select { |f| f.status == "pending" }.min_by { |f| [ f.starts_on, f.id ] }

  # Le statut de cotisation, tel que la pastille v1 le dit (« En ordre jusqu'au … »).
  def self.membership_fee(e)
    status = e.fee_status.to_s
    label = if %w[current offered].include?(status)
      I18n.t("administratio.members.fee_status_label.#{status}", date: I18n.l(e.membership_fees.select { |f| f.status == "paid" }.map(&:ends_on).max, format: "%-d %b %Y"))
    else
      I18n.t("administratio.members.fee_status_label.#{status}")
    end
    { key: status, label: label }
  end

  # Le suivi de la cotisation (v1 `_rangee`) : « demande envoyée le » seulement
  # si l'e-mail est vraiment parti, sinon le dernier paiement réel ; le rappel.
  def self.tracked(e)
    waiting = to_settle(e)
    paid = e.membership_fees.select { |f| f.status == "paid" && f.source.to_s.start_with?("paid") && f.paid_at }.max_by(&:paid_at)
    {
      requested_on: waiting&.requested_at&.to_date&.iso8601,
      paid_on: (waiting&.requested_at ? nil : paid&.paid_at&.to_date&.iso8601),
      reminder_on: waiting&.reminded_at&.to_date&.iso8601
    }
  end

  def self.row(e, account)
    m = e.member
    address = m.address.to_s
    waiting = to_settle(e)
    {
      id: e.id,
      member: display_name(m),
      other_addresses: m.secondary_emails.count(&:confirmed?),
      email: m.email,
      type: { key: e.membership_type, label: type_label(e.membership_type) },
      joined_on: e.joined_on&.iso8601,
      effectif_since: e.effectif_since&.iso8601,
      fee: membership_fee(e).merge(tracked(e)),
      fee_due: waiting&.amount_cents,
      account: account,
      address: address.presence,
      address_multiligne: address.include?("\n"),
      left_on: e.left_on&.iso8601,
      field_values: { joined_on: e.joined_on&.iso8601, address: address }
    }
  end
end
