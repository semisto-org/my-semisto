# Phase 6b (parité Academy, inc. 5) — champs d'inscription repris du legacy
# academy_training_registrations : covoiturage + lieu de départ (coordination des
# trajets), consentement photo (RGPD), note interne du coordinateur. Le paiement est
# déjà géré plus finement par le modèle Payment (paid_cents), et l'identité par le
# Contact (email/nom/téléphone) — on ne duplique donc que le métier manquant.
class AddRegistrationFieldsToParticipants < ActiveRecord::Migration[8.1]
  def change
    change_table :participants, bulk: true do |t|
      t.string  :carpooling                                   # préférence covoiturage (offre/cherche/non)
      t.string  :departure_city
      t.string  :departure_postal_code
      t.string  :departure_country
      t.boolean :photo_consent, default: false, null: false   # RGPD : autorise l'usage de sa photo
      t.text    :internal_note, default: "", null: false      # note privée du coordinateur
    end
  end
end
