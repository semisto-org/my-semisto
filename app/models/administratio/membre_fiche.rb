# v2 : la fiche d'un MEMBRE (une adhésion du hub), ouverte dans le tiroir de la
# liste React, telle que la fiche v1 (`administratio/members/show`) la montre :
# le type et la cotisation, l'adhésion, le registre (domicile, sortie datée),
# les cotisations ; en plus, lu tel quel, le journal daté des types (chaque
# changement est une ligne ajoutée, jamais réécrite) et les adresses e-mail.
# Ce qu'il faut pour les gestes du tiroir : la cotisation à régler (marquer
# payée, rappel) et les valeurs du registre.
class Administratio::MembreFiche
  V = Administratio::MembresVue

  attr_reader :enrollment

  def initialize(enrollment)
    @enrollment = enrollment
  end

  def as_json(*)
    e = enrollment
    m = e.member
    attente = e.next_pending_fee
    compte = User.exists?(member_id: e.member_id)
    {
      id: e.id,
      nom: V.nom(m),
      email: m.email,
      type: { cle: e.membership_type, libelle: V.libelle_type(e.membership_type) },
      cotisation: V.cotisation(e),
      joined_on: e.joined_on&.iso8601,
      effectif_since: e.effectif_since&.iso8601,
      compte: compte,
      # Créer le compte (v1) : en période calme, aucun e-mail ne part, la
      # confirmation le dit avant.
      compte_en_silence: !compte && User.quiet_email_for?(m.email),
      structure: e.structure&.name,
      registre: { address: m.address.to_s, left_on: e.left_on&.iso8601, leave_reason: e.leave_reason, raison: V.raison(e.leave_reason) },
      journal_types: e.membership_type_changes.sort_by { |c| [ c.effective_on, c.id ] }.map do |c|
        { type: V.libelle_type(c.membership_type), effective_on: c.effective_on.iso8601 }
      end,
      cotisations: e.membership_fees.sort_by { |f| [ f.starts_on, f.id ] }.reverse.map do |f|
        { id: f.id, du: f.starts_on.iso8601, au: f.ends_on.iso8601, montant_cents: f.amount_cents.to_i,
          statut: I18n.t("administratio.members.tableau.fiche.statut.#{f.offered? ? 'offered' : f.status}"), payee_le: f.paid_at&.to_date&.iso8601 }
      end,
      a_regler: attente && {
        id: attente.id, montant_cents: attente.amount_cents.to_i, du: attente.starts_on.iso8601, au: attente.ends_on.iso8601,
        demande_le: attente.requested_at&.to_date&.iso8601, rappel_le: attente.reminded_at&.to_date&.iso8601,
        # Le rappel (v1) : seulement pour un montant dû et une adresse où l'envoyer.
        rappel_possible: attente.amount_cents.to_i.positive? && m.email.present?
      },
      adresses: {
        principale: m.email,
        secondaires: m.secondary_emails.order(:id).map { |a| { id: a.id, email: a.email, confirmee: a.confirmed? } }
      }
    }
  end
end
