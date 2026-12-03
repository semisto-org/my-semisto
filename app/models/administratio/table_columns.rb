# 2026-11-01 (Michael) : les tableaux Recettes et Dépenses « façon Airtable ».
# Chacun choisit les colonnes qu'il voit et leur ordre ; le choix est retenu
# PAR PERSONNE (`users.view_preferences`, comme les autres choix d'affichage),
# pas par hub : c'est une façon de lire, pas une donnée.
#
# La préférence garde deux listes : `order` (les clés dans l'ordre voulu) et
# `hidden` (les clés masquées). Une colonne ajoutée plus tard, que la
# préférence ne connaît pas encore, reprend sa place par défaut (après sa
# voisine de gauche) au lieu de disparaître ou de tomber en bout de tableau.
# La colonne des actions (modifier, supprimer) n'en fait pas partie : elle reste
# toujours la dernière.
class Administratio::TableColumns
  TABLES = {
    "revenues" => {
      columns: %w[date number allocation pole amount_excl_vat category name client project vat_rate status
                  received_at payment_method piece total_incl_vat],
      # La case « Ventilée » double la colonne Projet : masquée d'office.
      hidden: %w[allocation payment_method]
    },
    "expenses" => {
      columns: %w[date number allocation supplier name category poles project amount_excl_vat vat_rate status
                  payment_date payment_type piece total_incl_vat],
      hidden: %w[allocation amount_excl_vat payment_type]
    },
    # v2 (A14) : les pièces du trimestre de la page TVA, au même tableau. Chaque
    # champ qui pèse sur la déclaration, puis la compta, comme les rangées v1
    # (`administratio/tva/_rangee_depense`, `_rangee_recette`) ; le repère de ce
    # qui manque et le libellé (qui ouvre la pièce) restent affichés.
    "tva_depenses" => {
      columns: %w[repere date name contrepartie vat_number vat_rate billing_zone supply_nature eu_vat_rate expense_type
                  category poles status piece ht tva ttc numero],
      hidden: [],
      required: %w[repere name]
    },
    # v2 (A11) : les factures d'achat Peppol, la file à traiter et ce qui a été
    # traité (v1 `administratio/peppol_invoices`) ; le fournisseur (qui ouvre la
    # facture) et, une fois traitée, son nom restent affichés.
    "peppol_a_traiter" => {
      columns: %w[date fournisseur tva numero objet paiement pdf ttc],
      hidden: %w[tva],
      required: %w[fournisseur]
    },
    "peppol_traitees" => {
      columns: %w[date nom statut par traitee_le depense ttc],
      hidden: [],
      required: %w[nom]
    },
    "tva_recettes" => {
      columns: %w[repere date name contrepartie vat_number vat_rate legal_rubric category pole status piece ht tva ttc numero],
      hidden: [],
      required: %w[repere name]
    },
    # 2026-11-01 (Michael) : le grand livre (Mouvements) passe au même tableau.
    # Entrée et sortie en deux colonnes, comme un extrait : chacune a son total.
    "transactions" => {
      columns: %w[date account counterpart memo category reconciliation source credit debit],
      hidden: %w[source],
      required: %w[counterpart]
    },
    # v2 (A7) : les mouvements de la Caisse, au même tableau que le grand
    # livre, sans la colonne du compte (c'est toujours la caisse). L'entrée et
    # la sortie avant le rapprochement : les montants restent à l'écran.
    "caisse" => {
      columns: %w[date counterpart memo category credit debit reconciliation source],
      hidden: %w[source],
      required: %w[counterpart]
    },
    # 2026-11-01 — le répertoire des fournisseurs ; la fiche de facturation
    # (n° de TVA, e-mail, ville) en colonnes, pour la qualité des données.
    "suppliers" => {
      columns: %w[name role pieces depenses recettes a_payer derniere membre semos vat_number email city],
      hidden: %w[email city]
    },
    # 2026-11-01 — les factures de vente émises dans Administratif.
    "sales_invoices" => {
      columns: %w[number date client title structure pole status delivery due_date amount_excl_vat total],
      hidden: %w[structure pole due_date amount_excl_vat],
      required: %w[title]
    },
    # 2026-11-01 — les notes de frais kilométriques.
    "mileage_claims" => {
      columns: %w[reference requester period journey kilometers rate amount status expense created],
      hidden: %w[journey rate expense created],
      required: %w[reference]
    },
    # 2026-11-01 — les ventes au comptoir.
    "sales" => {
      columns: %w[date articles buyer payment_method note total],
      hidden: %w[note],
      required: %w[articles]
    },
    # 2026-11-01 — les produits du comptoir ; la valeur du stock au prix TTC.
    "products" => {
      columns: %w[name sku vat_rate price stock value stock_kind active description],
      hidden: %w[value stock_kind description],
      required: %w[name]
    },
    # 2026-11-01 — les subsides d'une structure : accordé, reçu, justifié.
    "subsidies" => {
      columns: %w[title funder reference project pole status granted received to_receive justified to_justify decided_on report],
      hidden: %w[reference pole to_justify decided_on],
      required: %w[title]
    },
    # 2026-11-01 — les membres de l'ASBL (adhésions).
    "members" => {
      columns: %w[member email type joined_on effectif_since fee fee_due account address left_on],
      hidden: %w[email effectif_since address left_on],
      required: %w[member]
    },
    # 2026-11-01 — la liste nominative annuelle des volontaires (calculée :
    # une rangée par personne, ses défraiements dans le panneau).
    "volunteers" => {
      columns: %w[person email payments forfait km amount control],
      hidden: %w[email forfait],
      required: %w[person]
    }
  }.freeze

  # Une colonne qu'on ne peut pas masquer : sans elle, plus rien n'ouvre la pièce
  # (par défaut le libellé ; une table peut nommer la sienne, `required:`).
  REQUIRED = %w[name].freeze

  attr_reader :table

  def self.for(user, table)
    new(table, user&.view_preference(preference_key(table)))
  end

  def self.preference_key(table) = "administratio:columns:#{table}"

  def initialize(table, stored = nil)
    @table = table.to_s
    raise ArgumentError, "unknown table #{table}" unless TABLES.key?(@table)
    stored = stored.is_a?(Hash) ? stored : {}
    @order = merge_order(Array(stored["order"]).map(&:to_s))
    @hidden = stored.key?("hidden") ? sanitize_hidden(stored["hidden"]) : defaults[:hidden]
  end

  def all = @order
  def hidden = @hidden
  def visible?(column) = !@hidden.include?(column.to_s)
  def visible = @order.reject { @hidden.include?(_1) }
  def required?(column) = required.include?(column.to_s)
  def required = defaults.fetch(:required, REQUIRED)
  def default? = @order == defaults[:columns] && @hidden == defaults[:hidden]

  def to_preference = { "order" => @order, "hidden" => @hidden }

  # Le geste du menu « Colonnes » ou d'un glisser d'en-tête : l'ordre complet
  # et les colonnes masquées. Tout ce qui n'est pas une colonne connue est ignoré.
  def self.save!(user, table, order:, hidden:)
    columns = new(table, { "order" => Array(order), "hidden" => Array(hidden) })
    user.remember_view_preference!(preference_key(table), columns.to_preference)
    columns
  end

  def self.reset!(user, table)
    new(table) # valide la table
    return unless user.view_preferences.key?(preference_key(table))
    user.update_column(:view_preferences, user.view_preferences.except(preference_key(table)))
  end

  private

  def defaults = TABLES.fetch(@table)

  def merge_order(stored)
    known = defaults[:columns]
    result = stored.select { known.include?(_1) }.uniq
    known.each_with_index do |column, index|
      next if result.include?(column)
      left = known[0...index].reverse.find { result.include?(_1) }
      result.insert(left ? result.index(left) + 1 : 0, column)
    end
    result
  end

  def sanitize_hidden(list)
    Array(list).map(&:to_s).select { defaults[:columns].include?(_1) && !required.include?(_1) }.uniq
  end
end
