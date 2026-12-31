# Administratio — base des écrans de la lentille FINANCES du hub. Grant-gated
# (`administratio`) et hub-scopé via `current_hub` : toute lecture/écriture passe par
# `current_hub.cash_accounts` / `current_hub.transactions`, donc aucune fuite inter-hubs.
class Administratio::BaseController < InterfaceController
  self.interface_key = "administratio"
  include Administratio::FiscalYearScope

  PER_PAGE = 25
  # Listes de pièces (Dépenses, Recettes) : 100 par page, demande de Michael
  # (2026-10-20) — on parcourt un trimestre sans tourner les pages.
  PER_PAGE_RECORDS = 100

  private

  # v2 : l'adresse de la Gouvernance en React (`/app/administration/governance`),
  # avec la structure et, pour le tiroir d'un mandat, `record` (un id, ou `new_item`).
  def governance_v2_path(**query)
    [ "/app/administration/governance", query.compact.to_query.presence ].compact.join("?")
  end

  # #405 — filtre STRUCTURE d'un écran Administratio. Pose `@filter_structures`
  # (toutes les structures du hub, pour le sélecteur) et `@filter_structure` :
  #   • `required: false` → nil quand aucun `structure_id` valide n'est passé, ce
  #     qui veut dire « toutes les structures » (écrans de lecture agrégée) ;
  #   • `required: true`  → repli sur la structure par défaut du hub (écrans qui
  #     regardent forcément UNE structure, comme la caisse).
  # `find_by` sur le scope du hub : un id d'un AUTRE hub ne sélectionne rien (ISC-204).
  def set_structure_filter(required: false)
    @filter_structures = current_hub.structures.ordered
    @filter_structure = @filter_structures.find_by(id: params[:structure_id])
    @filter_structure ||= Structure.default_for(current_hub) if required
    @filter_structure
  end

  # Administratif façon Stripe, PR 5a — filtre MONTANT des listes (Dépenses,
  # Recettes) : bornes TTC comprises, saisies en euros (« 1 200,50 » accepté).
  # Une borne illisible est ignorée ; min > max est remis dans l'ordre.
  def amount_filter(scope)
    min, max = clamped_amount(params[:montant_min]), clamped_amount(params[:montant_max])
    min, max = max, min if min && max && min > max
    @clamped_amounts = [ min, max ]   # ce qui filtre VRAIMENT, pour la pastille
    return scope unless min || max
    scope.where(total_incl_vat_cents: min..max)
  end

  def clamped_amount(value)
    text = value.to_s.gsub(/[\s\u00a0€]/, "").tr(",", ".")
    return nil unless text.match?(/\A-?\d+(\.\d+)?\z/)
    (BigDecimal(text) * 100).round.to_i
  end

  # Pagination simple (offset/limit, patron Planto). Pose @total_count, @page, @pages
  # et renvoie la tranche de la page courante. Les totaux se calculent AVANT (sur le
  # scope complet), pas sur la page.
  def paginate(scope, per: PER_PAGE)
    @per_page = per
    @total_count = scope.count
    @pages = [ (@total_count.to_f / per).ceil, 1 ].max
    @page  = params[:page].to_i.clamp(1, @pages)
    scope.limit(per).offset((@page - 1) * per)
  end

  # #404 — nombre de mouvements rapprochés par pièce, pour la page affichée : UNE
  # requête groupée pour toute la page (jamais un `find_by` par ligne). Renvoie un
  # Hash{id => nombre} ; une pièce absente du hash n'est pas rapprochée.
  # Isolation : les ids viennent déjà d'un scope `current_hub`.
  def reconciled_counts_for(documents)
    ids = documents.map(&:id)
    return {} if ids.empty?
    Transaction.where(reconciled_document_type: documents.first.class.name, reconciled_document_id: ids)
               .group(:reconciled_document_id).count
  end

  # 2026-11-01 — les projets sur lesquels au moins une pièce de la liste est
  # ventilée : ce que propose le filtre « Projet ventilé » (archivés compris,
  # une pièce de l'an dernier y pointe peut-être encore).
  def allocated_projects(allocation_class, foreign_key, records)
    ids = allocation_class.where(foreign_key => records.select(:id)).distinct.select(:project_id)
    current_hub.projects.where(id: ids).includes(:pole).order(:name).to_a
  end

  # Les projets qu'on peut choisir dans la cellule « Projet » (les actifs du
  # hub, comme au formulaire de la pièce).
  def proposable_projects
    current_hub.projects.active.where(is_template: false).includes(:pole).order(:name).to_a
  end

  # Les comptes (Stripe, Triodos, caisse…) des mouvements rapprochés de chaque
  # pièce, sans doublon : { id de la pièce => [CashAccount, …] }. Sert le logo
  # de la colonne rapprochement des Recettes et des Dépenses (2026-11-01, Michael).
  def reconciled_accounts_for(documents)
    ids = documents.map(&:id)
    return {} if ids.empty?
    pairs = Transaction.where(reconciled_document_type: documents.first.class.name, reconciled_document_id: ids)
                       .distinct.pluck(:reconciled_document_id, :cash_account_id)
    accounts = CashAccount.where(id: pairs.map(&:last).uniq).index_by(&:id)
    pairs.group_by(&:first).transform_values { |ps| ps.filter_map { |(_, a)| accounts[a] }.sort_by(&:id) }
  end
end
