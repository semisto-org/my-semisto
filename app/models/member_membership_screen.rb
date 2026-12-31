# v2 : « Mon adhésion », le troisième onglet de « Mon profil », ce que rend
# l'écran My Semisto `MySemisto::MembershipController#show`
# (`my_semisto/membership/show`) :
# - chaque adhésion à l'association (hors hub produit) : statut adhérent ou
#   effectif, membre depuis, effectif depuis, la situation de la cotisation
#   (la dernière qui fait foi), le lien pour la régler, et « devenir effectif »
#   (l'explication, puis le formulaire ou la demande en attente) ;
# - les Assemblées Générales des périodes où la personne était effective.
#
# Le lien de paiement est un geste de l'écran : `pay_links: false` le retire
# (jeton Bearer). En prise d'identité, la demande « devenir effectif » ne se
# dépose pas (`can_request`).
class MemberMembershipScreen
  include AdministratioHelper
  include ActionView::Helpers::NumberHelper

  DATE = "%-d %B %Y".freeze

  attr_reader :member

  def initialize(member, pay_links:, assembly_prefix:, impersonation:, today: Date.current)
    @member = member
    @pay_links = pay_links
    @assembly_prefix = assembly_prefix
    @impersonation = impersonation
    @today = today
  end

  def as_json(*)
    {
      enrollments: enrollments.map { enrollment_json(_1) },
      assemblies: assemblies.map { assembly_json(_1) },
      can_request: !@impersonation
    }
  end

  private

  def enrollments
    @enrollments ||= member.member_enrollments
      .includes(:hub, membership_fees: :payments, membership_type_changes: [], full_member_requests: [])
      .to_a
  end

  def date(value) = value && I18n.l(value.to_date, format: DATE)

  def enrollment_json(enrollment)
    headcount = enrollment.membership_type == "effectif"
    pending = enrollment.membership_fees.find { _1.status == "pending" }
    {
      id: enrollment.id,
      hub: enrollments.size > 1 ? enrollment.hub.name : nil,
      type: enrollment.membership_type,
      type_label: I18n.t("my_semisto.membership.type_#{enrollment.membership_type}"),
      joined_on: date(enrollment.joined_on),
      effectif_since: headcount ? date(enrollment.effectif_since) : nil,
      fee: fee_text(enrollment, pending),
      pay: pay(pending),
      full_member_request: headcount ? nil : full_member_request(enrollment)
    }
  end

  # La cotisation : la dernière situation qui fait foi, comme la v1.
  def fee_text(enrollment, pending)
    covering = enrollment.membership_fees.select { _1.status == "paid" && _1.ends_on >= @today }.max_by(&:ends_on)
    if covering&.source == "offered_activity" && covering.participant
      I18n.t("my_semisto.membership.fee_offered_activity",
             activity: covering.participant.bucket&.name || I18n.t("my_semisto.membership.an_activity"), date: date(covering.ends_on))
    elsif covering&.source&.start_with?("offered")
      I18n.t("my_semisto.membership.fee_offered", date: date(covering.ends_on))
    elsif covering
      I18n.t("my_semisto.membership.fee_paid", amount: eur_cents(covering.amount_cents), paid_on: date(covering.paid_at), date: date(covering.ends_on))
    elsif pending&.requested_at
      I18n.t("my_semisto.membership.fee_requested", date: date(pending.requested_at))
    elsif pending
      I18n.t("my_semisto.membership.fee_to_settle", amount: eur_cents(pending.amount_cents), year: pending.starts_on.year)
    else
      I18n.t("my_semisto.membership.fee_none")
    end
  end

  def pay(pending)
    return nil unless @pay_links && pending
    payment = pending.payments.find { _1.status == "pending" && _1.amount_cents.to_i.positive? }
    return nil unless payment
    { url: Payment.page_url(payment.pay_token), label: I18n.t("my_semisto.membership.pay_now", amount: eur_cents(pending.amount_cents)) }
  end

  # Devenir effectif : la demande en attente (datée de la prochaine AG), ou rien
  # encore (le formulaire s'affiche).
  def full_member_request(enrollment)
    request = enrollment.full_member_requests.find(&:pending?)
    return { pending: nil } unless request
    next_assembly = GeneralAssembly.next_for(enrollment.hub, on: @today)
    text = if next_assembly
      I18n.t("my_semisto.membership.request_pending_with_ag", requested_on: date(request.created_at), date: date(next_assembly.held_on))
    else
      I18n.t("my_semisto.membership.request_pending_no_ag", requested_on: date(request.created_at))
    end
    { pending: text }
  end

  # Un effectif voit les AG qui tombent dans une de ses périodes de statut effectif.
  def assemblies
    enrollments.flat_map do |enrollment|
      enrollment.hub.general_assemblies.with_attached_documents.select { enrollment.full_member_on?(_1.held_on) }
    end.uniq.sort_by(&:held_on).reverse
  end

  def assembly_json(assembly)
    count = assembly.documents.attached? ? assembly.documents.size : 0
    {
      id: assembly.id,
      date: date(assembly.held_on),
      title: assembly.display_title,
      documents: count.positive? ? I18n.t("my_semisto.membership.assemblies.documents_count", count: count) : nil,
      url: "#{@assembly_prefix}/assemblies/#{assembly.id}"
    }
  end
end
