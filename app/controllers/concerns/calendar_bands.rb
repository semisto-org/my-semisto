# Bandeaux multi-jours du calendrier (ISC-161/162, parité Basecamp art. 1120).
#
# Un événement qui court sur plusieurs jours est **un objet continu** qui barre la
# semaine — pas une pastille répétée dans chaque case. Relevé dans le DOM du
# Basecamp de Michael le 2026-08-01 : un seul `<a class="scheduled-event--spanning">`
# large de toute la semaine, dans un conteneur `calendar-grid__week__spanned-items`
# posé par semaine. Terranova rendait N pastilles, une par case, dont les
# continuations portaient un `&nbsp;` — à l'écran, quatre dalles violettes
# disjointes séparées par les bordures des cases, illisibles comme *un* chantier.
#
# Ce module découpe chaque événement multi-jours en **segments de semaine** (un
# bandeau ne peut pas traverser un retour à la ligne de la grille) et empile les
# segments qui se chevauchent dans des **couloirs**. Le nombre de couloirs d'une
# semaine est retourné pour que la vue réserve exactement cette hauteur dans
# chaque case : sans réservation, le bandeau recouvrirait les pastilles du jour.
module CalendarBands
  extend ActiveSupport::Concern

  # Hauteur d'un couloir, en pixels : la barre elle-même (18) + l'interligne (2).
  # La vue s'en sert pour réserver la place ; le CSS s'en sert pour positionner.
  # Les deux DOIVENT lire la même constante, sinon les bandeaux dérivent.
  BAND_LANE_HEIGHT = 20

  # Décalage vertical du premier couloir sous le numéro du jour : padding de la
  # case (6) + pastille du numéro (24) + sa marge basse (4).
  BAND_TOP_OFFSET = 34

  # Les deux vues de l'outil Calendrier, et LAQUELLE s'ouvre par défaut.
  #
  # DIVERGENCE ASSUMÉE vis-à-vis de Basecamp (décision Michael, 2026-08-20, #769).
  #
  # Le relevé reste vrai et n'est pas retouché : au `getComputedStyle` sur le vrai
  # Basecamp le 2026-08-03 (viewport 616×757, VISUAL-SPEC.md §12), ouvrir leur
  # outil Calendar donne un `div.calendar-agenda__list` — une liste d'agenda, la
  # grille étant derrière le sélecteur de vue. #580 avait aligné le défaut là-dessus.
  # Michael a tranché l'inverse : **la vue par défaut est la GRILLE mensuelle**,
  # au même titre que la semaine au lundi. La parité Basecamp porte sur la
  # fonction et la structure, pas sur ce choix-là. L'agenda n'est pas supprimé —
  # il reste à un clic, et `?view=agenda` le rend toujours.
  #
  # Le défaut est écrit ICI, dans le seul module que le calendrier de projet et
  # le calendrier général partagent : deux littéraux dans deux contrôleurs, ce
  # sont deux défauts libres de diverger au prochain passage.
  CALENDAR_VIEWS       = %w[calendar agenda].freeze
  DEFAULT_CALENDAR_VIEW = "calendar"

  private

  # Vue demandée par l'URL, ou la grille mensuelle. Le paramètre reste sur liste
  # blanche : `?view=n_importe_quoi` retombe sur le défaut plutôt que de rendre du vide.
  def calendar_view
    CALENDAR_VIEWS.include?(params[:view]) ? params[:view] : DEFAULT_CALENDAR_VIEW
  end

  # Découpe les événements multi-jours de `recordings` en bandeaux hebdomadaires.
  # Retourne `[bandeaux_par_lundi, nombre_de_couloirs_par_lundi]`.
  #
  # `miens` — ISC-1078 (#1171) : l'ensemble des identifiants de RECORDING qui
  # concernent le lecteur (il y participe ou il les organise), calculé une fois
  # par le contrôleur. Le bandeau porte le booléen ; le partial le lit tel quel,
  # il ne le recalcule jamais.
  #
  # `nil` n'est PAS `false`, et la nuance porte tout l'écran : le calendrier de
  # PROJET ne passe pas cet argument, et ses bandeaux sortent avec `mine: nil` —
  # « cet écran ne dit rien de ça ». Le partial rend alors son habit d'origine, au
  # lieu d'atténuer tout un calendrier où l'on est membre par construction.
  #
  # `archives` — ISC-1337 (#1273) : l'ensemble des identifiants de PROJET rangés,
  # calculé une fois par le contrôleur, exactement comme `miens`. Le bandeau porte
  # le booléen ; le partial le lit tel quel. `nil` vaut « cet écran ne dit rien de
  # ça » — le calendrier de PROJET ne passe pas l'argument.
  def build_bands(recordings, grid_start, grid_end, week_start: :monday, miens: nil, archives: nil)
    bands = Hash.new { |h, k| h[k] = [] }

    recordings.each do |r|
      e = r.recordable
      # Une tâche tombe un seul jour (2026-10-27 : plus de plage de dates) — seul
      # un événement multi-jours fait un bandeau.
      first_day, last_day =
        if e.respond_to?(:starts_at) && e.starts_at
          [ e.starts_at.to_date, (e.ends_at || e.starts_at).to_date ]
        end
      next unless first_day
      next unless last_day > first_day # un jour = une pastille, pas un bandeau

      cursor = [ first_day, grid_start ].max
      stop   = [ last_day, grid_end ].min
      while cursor <= stop
        week    = cursor.beginning_of_week(week_start)
        seg_end = [ week + 6, stop ].min
        bands[week] << {
          recording: r, entry: e, kind: e.is_a?(Todo) ? :todo : :event,
          col: (cursor - week).to_i + 1, span: (seg_end - cursor).to_i + 1,
          # « Où commence et où finit VRAIMENT l'événement » — pas le segment :
          # c'est ce qui décide des coins arrondis, donc de la lecture « ça
          # continue la semaine prochaine ».
          starts_here: cursor == first_day, ends_here: seg_end == last_day,
          # ISC-1040 (#1161) — un bandeau multi-jours annulé se barre comme la
          # puce. Le drapeau vient d'ici, pas d'un `entry.cancelled?` en vue.
          cancelled: e.respond_to?(:cancelled?) && e.cancelled?,
          # ISC-1078 (#1171) — voir le commentaire de la signature : `nil` = « cet
          # écran ne distingue pas », `false` = « ce n'est pas pour moi ».
          mine: miens && miens.include?(r.id),
          # ISC-1337 (#1273) — « ce chantier est rangé ». Indépendant de
          # `cancelled` : les deux marqueurs coexistent sur le même bandeau
          # sans que l'un efface l'autre (ISC-1344).
          archived: archives ? archives.include?(r.bucket_id) : false
        }
        cursor = seg_end + 1
      end
    end

    lanes = bands.transform_values { |list| assign_lanes!(list) }
    [ bands, lanes ]
  end

  # Empilage glouton : un bandeau prend le premier couloir dont la dernière
  # colonne occupée est derrière lui. Retourne le nombre de couloirs utilisés —
  # c'est la hauteur que la vue doit réserver dans les cases de cette semaine.
  def assign_lanes!(list)
    list.sort_by! { |b| [ b[:col], -b[:span] ] }
    occupied = []
    list.each do |b|
      lane = occupied.index { |last_col| last_col < b[:col] } || occupied.size
      occupied[lane] = b[:col] + b[:span] - 1
      b[:lane] = lane + 1
    end
    occupied.size
  end
end
