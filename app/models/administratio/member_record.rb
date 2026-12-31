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
      nom: V.nom(m),
      email: m.email,
      type: { cle: e.membership_type, libelle: V.type_label(e.membership_type) },
      cotisation: V.cotisation(e),
      joined_on: e.joined_on&.iso8601,
      effectif_since: e.effectif_since&.iso8601,
      compte: account,
      # Créer le compte (v1) : en période calme, aucun e-mail ne part, la
      # confirmation le dit avant.
      account_in_silence: !account && User.quiet_email_for?(m.email),
      structure: e.structure&.name,
      registre: { address: m.address.to_s, left_on: e.left_on&.iso8601, leave_reason: e.leave_reason, raison: V.raison(e.leave_reason) },
      journal_types: e.membership_type_changes.sort_by { |c| [ c.effective_on, c.id ] }.map do |c|
        { type: V.type_label(c.membership_type), effective_on: c.effective_on.iso8601 }
      end,
      cotisations: e.membership_fees.sort_by { |f| [ f.starts_on, f.id ] }.reverse.map do |f|
        { id: f.id, du: f.starts_on.iso8601, au: f.ends_on.iso8601, amount_cents: f.amount_cents.to_i,
          statut: I18n.t("administratio.members.tableau.fiche.statut.#{f.offered? ? 'offered' : f.status}"), paid_on: f.paid_at&.to_date&.iso8601 }
      end,
      a_regler: waiting && {
        id: waiting.id, amount_cents: waiting.amount_cents.to_i, du: waiting.starts_on.iso8601, au: waiting.ends_on.iso8601,
        requested_on: waiting.requested_at&.to_date&.iso8601, reminder_on: waiting.reminded_at&.to_date&.iso8601,
        # Le rappel (v1) : seulement pour un montant dû et une adresse où l'envoyer.
        possible_reminder: waiting.amount_cents.to_i.positive? && m.email.present?
      },
      adresses: {
        # #98 (sécurité) — null : un admin les gère ici ; sinon pourquoi pas.
        refus: address_refusal(account),
        principale: m.email,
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
