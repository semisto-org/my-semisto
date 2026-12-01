# ISC-932 (#1051, phase 3) — LE POINT DE VUE : CE QUI REGROUPE LES PHOTOS
# PROCHES, POUR QUE L'AVANT / APRÈS EXISTE.
#
# ═══ LE GESTE QU'ON VIENT CHERCHER ═══════════════════════════════════════════
#
# Un album de chantier raconte une transformation. Le geste que tout le monde
# fait devant lui, c'est de poser deux vues du MÊME endroit à deux dates l'une
# sur l'autre. Encore faut-il savoir ce qu'est « le même endroit » : quarante
# photos éparpillées sur un plan ne forment pas des couples toutes seules.
#
# Un POINT DE VUE est un groupe de photos proches dans l'espace. Il porte des
# DATES ; s'il en porte au moins deux, il offre un glissement entre la plus
# ancienne et la plus récente. S'il n'en porte qu'une, il n'offre RIEN — un
# curseur qui ne compare rien est pire qu'une absence, il fait croire à une
# panne.
#
# ═══ POURQUOI C'EST DU SQL, ET NON UNE BOUCLE RUBY ═══════════════════════════
#
# L'ISC l'exige (« en base et non en Ruby photo par photo »), et la raison tient
# en un chiffre : `ImmichClient::MAX_PAGES` autorise ~3 000 médias. Un
# regroupement écrit en Ruby serait, dans sa forme naïve, une comparaison de
# chaque photo à toutes les autres — 4,5 millions de distances à chaque
# affichage de la page. Ici le regroupement est une opération d'ENSEMBLE,
# écrite une fois : un `GROUP BY` sur une colonne dérivée, que PostgreSQL fait
# en un passage de tri.
#
# Les médias ne vivent pas en base (Terranova ne garde aucune ligne par photo —
# c'est le contrat de persistance des phases 1 et 2), donc les points arrivent
# dans la requête par un `VALUES`. Ce n'est pas un détour : c'est exactement ce
# que `VALUES` est, une table littérale, et le moteur d'agrégation travaille
# dessus comme sur n'importe quelle autre.
#
# ═══ POURQUOI UNE GRILLE, ET NON UN VRAI CLUSTERING ══════════════════════════
#
# La tentation était le regroupement par PROXIMITÉ TRANSITIVE (composantes
# connexes d'un graphe « à moins de N mètres »), exprimable en CTE récursive et
# donc tout aussi « en base ». Il a été écarté pour deux raisons mesurées, pas
# par goût :
#
#   1. LE CHAÎNAGE. Le lien simple relie de proche en proche : un designer qui
#      photographie en marchant pose une photo tous les trois mètres, et tout le
#      jardin devient UN SEUL point de vue. Un point de vue qui couvre tout ne
#      désigne plus rien.
#
#   2. L'URL. ISC-932 exige qu'une comparaison se PARTAGE par une URL qui la
#      rouvre telle quelle. L'identité d'une composante connexe dépend des
#      photos présentes : ajouter une vue à l'album renomme le groupe, et le
#      lien collé dans un rapport client tombe dans le vide. Une case de grille,
#      elle, ne dépend que du plan — sa clé est la même l'an prochain.
#
# Le défaut assumé de la grille est la FRONTIÈRE : deux photos distantes de dix
# centimètres mais de part et d'autre d'un bord tombent dans deux cases. Il est
# borné (il ne concerne que les abords des lignes), il ne fabrique jamais de
# faux regroupement — et il se répare à la main, puisque la phase 1 permet de
# déplacer une épingle.
class WorksiteViewpoints
  # Le côté d'une case, en mètres. « Le même endroit » pour un humain qui
  # revient photographier son chantier : trois mètres, soit à peu près un pas de
  # recul et un pas de côté. Plus grand, deux scènes différentes se confondent ;
  # plus petit, deux visites du même coin ne se rejoignent jamais — et le GPS
  # d'un téléphone se trompe déjà de 5 à 10 m sous les arbres (cf.
  # `WorksiteAlbum`), ce que la pose à la main de la phase 1 sert à corriger.
  COTE_M = 3.0

  # Un point de vue tel que l'écran le lit. `x`/`y` sont le centre du groupe en
  # fractions de scène (0..1), `dates` le nombre de JOURS distincts — c'est lui,
  # et non le nombre de photos, qui décide s'il y a quelque chose à comparer :
  # trois photos du même matin ne racontent aucune transformation.
  Viewpoint = Data.define(:key, :x, :y, :size, :dates, :first_on, :last_on, :oldest, :newest) do
    def comparable? = dates >= 2
  end

  # `pins` : des `WorksiteAlbum::Pin` (leur média porte `taken_at`).
  # `width_m`/`height_m` : les dimensions de la scène — c'est ce qui convertit
  # `COTE_M` en fraction, donc ce qui rend la proximité MÉTRIQUE et non
  # graphique. Sans elles, un plan de 200 m et un plan de 10 m regrouperaient à
  # la même distance à l'écran, ce qui n'a aucun sens sur le terrain.
  def initialize(pins:, width_m:, height_m:)
    @pins = Array(pins).select { |pin| pin.media.taken_at.present? }
    @width_m = width_m.to_f
    @height_m = height_m.to_f
  end

  # Les points de vue, les plus riches d'abord : d'abord ceux qui ont le plus de
  # dates (ce sont eux qui racontent quelque chose), puis le plus de photos.
  def all
    return [] if @pins.empty? || !@width_m.positive? || !@height_m.positive?

    rows.map do |row|
      Viewpoint.new(key: "#{row['col']}.#{row['row']}",
                    x: row["cx"].to_f.round(4), y: row["cy"].to_f.round(4),
                    size: row["medias"].to_i, dates: row["dates"].to_i,
                    first_on: to_date(row["first_on"]), last_on: to_date(row["last_on"]),
                    oldest: medias_by_id[row["oldest_asset"]],
                    newest: medias_by_id[row["newest_asset"]])
    end
  end

  private

  def medias_by_id = @medias_by_id ||= @pins.to_h { |pin| [ pin.media.id.to_s, pin.media ] }

  def to_date(value) = value.is_a?(Date) ? value : Date.parse(value.to_s)

  # LE REGROUPEMENT, en une requête.
  #
  # `AT TIME ZONE` n'est pas décoratif : une photo prise à 00 h 30 le 3 mai à
  # Yvoir est enregistrée 22 h 30 le 2 mai en UTC. Compter les jours en UTC
  # ferait de deux visites du même matin deux dates — et inventerait un
  # avant/après qui n'a pas eu lieu. Le fuseau est CELUI DE L'APPLICATION, lu et
  # non recopié.
  #
  # `array_agg(… ORDER BY …)[1]` plutôt que deux sous-requêtes corrélées : la
  # plus ancienne et la plus récente sortent du MÊME passage d'agrégation que le
  # compte et le centre. L'égalité de date est départagée par l'identifiant, pour
  # qu'un rechargement rende toujours la même paire — une comparaison qui change
  # toute seule n'est pas partageable.
  def rows
    ActiveRecord::Base.connection.select_all(sql).to_a
  end

  def sql
    lignes = @pins.map do |pin|
      ActiveRecord::Base.sanitize_sql_array([ "(?, ?, ?, ?)",
                                              pin.media.id.to_s, pin.x.to_f, pin.y.to_f,
                                              pin.media.taken_at.utc.strftime("%Y-%m-%d %H:%M:%S.%6N") ])
    end.join(", ")
    fuseau = ActiveRecord::Base.connection.quote(Time.zone.tzinfo.name)

    <<~SQL.squish
      /* worksite_viewpoints */
      WITH points (asset_id, x, y, taken_at) AS (VALUES #{lignes}),
      cases AS (
        SELECT asset_id::text AS asset_id,
               x::float8 AS x,
               y::float8 AS y,
               taken_at::timestamp AS taken_at,
               (((taken_at::timestamp AT TIME ZONE 'UTC') AT TIME ZONE #{fuseau}))::date AS taken_on,
               floor(x::float8 / #{cote_x})::int AS col,
               floor(y::float8 / #{cote_y})::int AS row
        FROM points
      )
      SELECT col, row,
             avg(x) AS cx,
             avg(y) AS cy,
             count(*) AS medias,
             count(DISTINCT taken_on) AS dates,
             min(taken_on) AS first_on,
             max(taken_on) AS last_on,
             (array_agg(asset_id ORDER BY taken_at ASC, asset_id ASC))[1] AS oldest_asset,
             (array_agg(asset_id ORDER BY taken_at DESC, asset_id ASC))[1] AS newest_asset
      FROM cases
      GROUP BY col, row
      ORDER BY dates DESC, medias DESC, col ASC, row ASC
    SQL
  end

  # Le côté de la case en FRACTIONS de scène, un par axe : la scène n'est pas
  # carrée (1600×900 unités pour width_m × height_m mètres), donc trois mètres
  # ne valent pas la même fraction en largeur et en hauteur. Une seule valeur
  # aurait fait des cases rectangulaires sur le terrain — « le même endroit »
  # aurait dépendu de l'orientation du chantier.
  def cote_x = (COTE_M / @width_m)
  def cote_y = (COTE_M / @height_m)
end
