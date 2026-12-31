# Administratif façon Stripe, PR 3 (2026-10-20) — le modèle de LISTE partagé :
# onglets de statut, rangée de filtres, résumé, plage et pagination
# (`administratio/_liste_*`). Posé d'abord sur Dépenses, repris par les autres
# listes (Recettes, Mouvements, Frais km).
module AdministratioListHelper
  LIST_PARAMS = %w[q quarter structure_id pole_id project_id justificatif montant_min montant_max status].freeze
  # 2026-10-22 — un lien de la liste qui ne porte AUCUN filtre le dit, pour ne
  # pas être pris pour un retour sur la liste (même marqueur que l'écran React, `filters=aucun`).
  NO_FILTER_MARKER = { filtres: "aucun" }.freeze

  # Les filtres courants à reporter dans un lien (sans `page` ni `except`).
  def list_keep(*except)
    keep = request.query_parameters.slice(*LIST_PARAMS).except(*except.map(&:to_s))
                  .compact_blank.symbolize_keys
    keep.keys.intersect?(LIST_PARAMS.map(&:to_sym) - %i[structure_id]) ? keep : keep.merge(NO_FILTER_MARKER)
  end

  # « 1–25 sur 132 », ou « 6 résultats » sur une seule page.
  def list_range(page, per, total)
    return t("administratio.liste.resultats", count: total) if total <= per
    start = (page - 1) * per + 1
    finish = [ page * per, total ].min
    t("administratio.liste.plage", start: start, finish: finish, total: total)
  end

  def list_active_filters?(*keys)
    keys.any? { |c| params[c].present? }
  end

  # Badge de statut des listes : sobre, rectangle arrondi, filet intérieur.
  def list_badge(classes, label)
    tag.span(label, class: "inline-flex rounded-md px-1.5 text-xs font-medium leading-5 ring-1 ring-inset #{classes}")
  end

  # PR 5a — libellé de la pastille Montant, lu sur les bornes RETENUES par le
  # filtre (en centimes, déjà remises dans l'ordre) : « Montant : 100 € – 500 € »,
  # « ≥ 1 000 € », « ≤ 500 € » ; rien de retenu → « Montant ».
  def list_amount_label(min, max)
    title = t("administratio.liste.montant.titre")
    return title unless min || max
    value = if min && max then t("administratio.liste.montant.entre", min: list_euros(min), max: list_euros(max))
    elsif min then t("administratio.liste.montant.au_moins", min: list_euros(min))
    else t("administratio.liste.montant.au_plus", max: list_euros(max))
    end
    "#{title} : #{value}"
  end

  # « 1 000 € » pour un compte rond, « 500,50 € » sinon.
  def list_euros(cents)
    eur_cents(cents).sub(/,00(?= €\z)/, "")
  end

  # La borne réécrite dans le champ, au format français (« 1 000,00 »).
  def list_amount_input(cents)
    cents && eur_cents(cents).delete_suffix(" €")
  end

  # PR 5a — le liseré de pôle (4 px) en tête de ligne, à la demande de Michael :
  # une image de fond sur la première cellule (elle passe au-dessus du survol et
  # ne décale aucune colonne). Plusieurs pôles = segments égaux ; aucun = rien.
  def list_pole_style(poles)
    poles = Array(poles).compact.sort_by(&:position).first(3)
    return nil if poles.empty?
    no = 100.0 / poles.size
    segments = poles.each_with_index.map { |p, i| "#{pole_color_of(p)} #{format("%g", (i * no).round(2))}% #{format("%g", ((i + 1) * no).round(2))}%" }
    "background-image:linear-gradient(to bottom, #{segments.join(", ")});background-size:4px 100%;background-repeat:no-repeat"
  end

  # 2026-11-01 (Michael) : la rangée d'une pièce liée à un pôle prend un fond
  # léger de la couleur du pôle (le premier, s'il y en a plusieurs ; le liseré
  # de tête dit les autres). La teinte se dose en CSS (`.tn-pole-row`).
  def list_pole_tint(poles)
    pole = Array(poles).compact.min_by(&:position)
    pole && "--tn-pole: #{pole_color_of(pole)}"
  end

  # ── Les colonnes choisies (Administratio::TableColumns) ───────────────────
  # Lues une fois par requête : la liste, son en-tête et chaque rangée les
  # demandent, la réponse de l'édition en ligne aussi.
  def table_columns(table)
    @table_columns ||= {}
    @table_columns[table.to_s] ||= Administratio::TableColumns.for(Current.user, table)
  end

  # Un libellé propre à une table (`columns.<table>.<colonne>`) l'emporte sur
  # le libellé commun (`columns.noms.<colonne>`).
  def table_column_label(column, table = nil)
    shared = t("administratio.liste.colonnes.noms.#{column}")
    table ? t("administratio.liste.colonnes.tables.#{table}.#{column}", default: shared) : shared
  end

  # Les cellules d'une rangée (ou d'un en-tête) dans l'ordre choisi ; les
  # masquées restent dans le DOM, cachées par la feuille de style de la liste,
  # pour qu'un clic dans le menu les montre sans recharger.
  def table_columns_cells(table, cells)
    safe_join(table_columns(table).all.filter_map { |column| cells[column] })
  end

  # 2026-11-27 (Michael) : en tête de chaque rangée, une icône ouvre le détail
  # dans le panneau latéral, sans devoir défiler jusqu'à la colonne des actions.
  # La cellule ne porte pas de `data-col` : elle ne se masque ni ne se déplace,
  # et `data-col-head` la garde en première place quand on réordonne.
  def table_open_head(th_class)
    tag.th(tag.span(t("administratio.liste.ouvrir_detail"), class: "sr-only"),
           class: "#{th_class.sub(/\bpx-\d\b/, "pr-0")} w-px", data: { header_column: "" })
  end

  def table_open_cell(url, td_class, testid: nil)
    label = t("administratio.liste.ouvrir_detail")
    tag.td(class: "#{td_class.sub(/\bpx-\d\b/, "pr-0")} w-px", data: { header_column: "" }) do
      link_to url, class: "link-plain inline-flex h-7 w-7 items-center justify-center rounded-md text-loam-400 transition hover:bg-loam-100 hover:text-adm-ink focus-visible:text-adm-ink",
              title: label, aria: { label: label },
              data: { turbo_frame: "document_modal", testid: testid || "table-open-detail" } do
        dash_icon("panel-right", size: 16)
      end
    end
  end

  # La règle qui cache les colonnes masquées du tableau `table`. Une feuille de
  # style plutôt qu'un attribut par cellule : les rangées renvoyées par
  # l'édition en ligne la suivent sans rien savoir.
  def table_columns_style(table)
    selectors = table_columns(table).hidden.map { |c| %([data-columns-table="#{table}"] [data-col="#{c}"]) }
    # Des clés de la liste blanche seulement : rien de saisi ne passe ici.
    css = selectors.any? ? "#{selectors.join(",")}{display:none}" : ""
    tag.style(css.html_safe, data: { table_columns_target: "style" }) # rubocop:disable Rails/OutputSafety
  end

  def list_pole_title(poles)
    poles = Array(poles).compact.sort_by(&:position)
    return nil if poles.empty?
    t("administratio.liste.pole_sr", poles: poles.map(&:label).join(", "))
  end

  # 2026-10-21 — le nom d'un fournisseur, cliquable vers SA page. Un contact
  # ouvre la page du contact ; un nom tapé, la page par nom (qui renvoie vers le
  # contact s'il n'y en a qu'un de ce nom). `_top` : depuis le panneau latéral,
  # la page remplace l'écran au lieu de s'ouvrir dans le cadre.
  def list_supplier_link(label, contact: nil, name: nil, testid: nil, css_class: "truncate")
    path = if contact then administratio_supplier_path(contact)
    elsif name.present? then by_name_administratio_suppliers_path(nom: name.squish)
    end
    return tag.span(label, class: css_class) unless path
    link_to label, path, class: "link-plain #{css_class} underline-offset-2 hover:text-adm-ink hover:underline",
            data: { turbo_frame: "_top", testid: testid }
  end

  # 2026-10-22 (Michael) — la colonne sans libellé en 3e position : une case
  # pleine si la pièce est ventilée sur au moins un projet, vide sinon. Lue sur
  # `allocations` préchargées (aucune requête par rangée).
  def list_allocation(record, prefix)
    names = record.allocations.map { |a| a.project&.name }.compact
    allocated = record.allocations.any?
    title = allocated ? t("administratio.liste.ventilation.oui", projects: names.join(", ")) : t("administratio.liste.ventilation.non")
    svg_box = if allocated
      %(<rect x="3" y="3" width="18" height="18" rx="4" fill="currentColor" stroke="currentColor"/><path d="m8 12.5 3 3 5-6" stroke="#fff"/>)
    else
      %(<rect x="3.5" y="3.5" width="17" height="17" rx="4"/>)
    end
    svg = tag.svg(svg_box.html_safe, viewBox: "0 0 24 24", width: 16, height: 16, fill: "none", stroke: "currentColor",
                  "stroke-width": 2, "stroke-linecap": "round", "stroke-linejoin": "round", "aria-hidden": "true")
    tag.span(svg + tag.span(title, class: "sr-only"), title: title,
             class: "inline-flex #{allocated ? "text-adm" : "text-loam-300"}",
             data: { testid: "#{prefix}-ventilation", allocated: allocated.to_s })
  end

  # 2026-11-01 — pourquoi la date, le compte et le montant d'un mouvement ne se
  # modifient pas d'ici (nil : ils se modifient). Ceux d'un extrait bancaire et
  # ceux d'une pièce payée en espèces suivent leur source.
  def frozen_transaction(tx)
    if tx.cash_generated? then t("administratio.transactions.tableau.fige_caisse")
    elsif tx.bank_ref.present? then t("administratio.transactions.tableau.fige_banque")
    end
  end

  # Un montant de mouvement « 1 234,56 », sans signe (la colonne dit le sens).
  def transaction_amount(cents) = number_with_precision(cents.abs / 100.0, precision: 2, delimiter: "\u00a0", separator: ",")
end
