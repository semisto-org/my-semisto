# v2 : la fiche d'un MEMBRE (une adhésion du hub), ouverte dans le tiroir de la
# liste React, telle que la fiche v1 (`administratio/members/show`) la montre :
# le type et la cotisation, l'adhésion, le registre (domicile, sortie datée),
# les cotisations ; en plus, lu tel quel, le journal daté des types (chaque
# changement est une ligne ajoutée, jamais réécrite) et les adresses e-mail.
# Ce qu'il faut pour les gestes du tiroir : la cotisation à régler (marquer
# payée, rappel) et les valeurs du registre.
class Administratio::MemberRecord
  V = Administratio::MembersView

  attr_reader :enrollment, :admin

  def initialize(enrollment, admin: false)
    @enrollment = enrollment
    @admin = admin
  end

  def as_json(*)
    e = enrollment
    m = e.member
    waiting = e.next_pending_fee
    account = User.exists?(member_id: e.member_id)
    {
      id: e.id,
      name: V.display_name(m),
      email: m.email,
      type: { key: e.membership_type, label: V.type_label(e.membership_type) },
      membership_fee: V.membership_fee(e),
      joined_on: e.joined_on&.iso8601,
      effectif_since: e.effectif_since&.iso8601,
      account: account,
      # Créer le compte (v1) : en période calme, aucun e-mail ne part, la
      # confirmation le dit avant.
      account_in_silence: !account && User.quiet_email_for?(m.email),
      structure: e.structure&.name,
      register: { address: m.address.to_s, left_on: e.left_on&.iso8601, leave_reason: e.leave_reason, reason: V.reason(e.leave_reason) },
      journal_types: e.membership_type_changes.sort_by { |c| [ c.effective_on, c.id ] }.map do |c|
        { type: V.type_label(c.membership_type), effective_on: c.effective_on.iso8601 }
      end,
      membership_fees: e.membership_fees.sort_by { |f| [ f.starts_on, f.id ] }.reverse.map do |f|
        { id: f.id, from: f.starts_on.iso8601, until: f.ends_on.iso8601, amount_cents: f.amount_cents.to_i,
          status: I18n.t("administratio.members.tableau.fiche.statut.#{f.offered? ? 'offered' : f.status}"), paid_on: f.paid_at&.to_date&.iso8601 }
      end,
      to_settle: waiting && {
        id: waiting.id, amount_cents: waiting.amount_cents.to_i, from: waiting.starts_on.iso8601, until: waiting.ends_on.iso8601,
        requested_on: waiting.requested_at&.to_date&.iso8601, reminder_on: waiting.reminded_at&.to_date&.iso8601,
        # Le rappel (v1) : seulement pour un montant dû et une adresse où l'envoyer.
        possible_reminder: waiting.amount_cents.to_i.positive? && m.email.present?
      },
      addresses: {
        # #98 (sécurité) — null : un admin les gère ici ; sinon pourquoi pas.
        refusal: address_refusal(account),
        main: m.email,
        secondary: m.secondary_emails.order(:id).map { |a| { id: a.id, email: a.email, confirmed: a.confirmed? } }
      }
    }
  end

  private

  def address_refusal(account)
    code = if account then "compte_gere_par_la_personne"
    elsif !admin then "admins_seulement"
    end
    code && { code: code, message: I18n.t("adresses_secondaires.flash.#{code}") }
  end
end
