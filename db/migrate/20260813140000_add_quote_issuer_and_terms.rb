# Vague DEVIS (réponses 1→9 de Michael, 2026-08-12) — ce que la donnée ne
# portait pas encore.
#
# `structures` : un devis dit QUI l'émet. La structure juridique portait son nom,
# son numéro d'entreprise et son régime TVA — de quoi tenir une comptabilité,
# pas de quoi écrire un document commercial. Michael : « Reprendre les
# coordonnées de l'ASBL. Conditions générales de vente sur
# semisto.org/fr/conditions-generales. Délai de paiement : 30 jours. » L'adresse,
# le contact, l'IBAN et les CGV vivent donc là où vit l'identité de l'émetteur —
# pas dans les réglages d'une lentille, qui n'émet rien.
#
# `quotes` : l'acompte (réponse 7 : 50 % à la commande) est un TERME du devis, il
# se fige avec lui — un devis envoyé à 50 % ne doit pas se relire à 30 % parce
# que la politique du hub a changé depuis. Et `accepted_via` dit par quel chemin
# l'accord est arrivé (réponse 2 : les deux sont ouverts) : le porteur depuis sa
# page, ou l'équipe pour un accord reçu par ailleurs.
class AddQuoteIssuerAndTerms < ActiveRecord::Migration[8.1]
  def change
    change_table :structures, bulk: true do |t|
      t.text   :address,  null: false, default: ""
      t.string :email,    null: false, default: ""
      t.string :phone,    null: false, default: ""
      t.string :iban,     null: false, default: ""
      t.string :website,  null: false, default: ""
      t.string :terms_url, null: false, default: ""
    end

    change_table :quotes, bulk: true do |t|
      t.integer :deposit_percent
      t.string  :accepted_via
      # Qui a accepté, en clair. Le porteur n'est pas un `User` (il vit dans My
      # Semisto, côté Member) : aucun Event ne peut le porter comme acteur. Son
      # nom se pose donc SUR le devis, à côté de la date — c'est là qu'on le
      # cherchera dans six mois, pas dans un flux d'activité.
      t.string  :accepted_by_name
    end
  end
end
