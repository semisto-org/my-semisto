# Monte, en DÉV, un jardin-forêt complet — celui qu'on photographie pour la
# planche de validation visuelle.
#
# Pourquoi un jardin entier et pas des fixtures : « un état jugé sans données
# est un état non vérifié ». Une palette de deux lignes ne montre ni le tri par
# strate, ni les colonnes botaniques, ni les alertes ; un plan sans composition
# ne montre pas la coupe de strates. Ce script sème donc un projet plausible —
# un coteau exposé sud à Yvoir — en passant par les MÊMES chemins que l'app
# (Recording.compose!, install_tool!), jamais par du SQL.
#
#   bin/rails runner script/conceptio_demo_seed.rb
#
# Idempotent : relancé, il retrouve son projet par son nom et complète ce qui
# manque au lieu d'empiler des doublons.
require "securerandom"

NOM = "Jardin-forêt du Coteau — Yvoir".freeze

hub = Hub.find_by(name: "Wallonie") || Hub.first
user = User.find_by(email_address: "m.brasseur@exemple.org") || User.first
abort "aucun hub / utilisateur en base" unless hub && user

design = Project.find_or_create_by!(hub: hub, name: NOM, kind: "design") do |p|
  p.creator = user
  p.access = "all_access"
end
design.update!(design_phase: "detailed_design", design_area_m2: 2400,
               design_project_type: "prive", design_kind: "client",
               description: "Coteau exposé sud, sol schisteux drainant, source en pied de parcelle. Le porteur veut nourrir sa famille et accueillir des groupes.")

# ── La scène ──────────────────────────────────────────────────────────────
plan_tool = design.tools.find_by(kind: "plan") || design.install_tool!(kind: "plan", creator: user)
scene_recording = plan_tool.root_recording
scene = scene_recording.recordable
scene.update!(width_m: 60, height_m: 40,
              calibration: { "points" => [ [ 0.12, 0.86 ], [ 0.52, 0.86 ] ], "px_per_m" => 24.0, "distance_m" => 25.0 })

# Ancrage Lambert 72 + grille d'altitudes SYNTHÉTIQUE (un coteau exposé sud,
# comme le dit la description du projet). Sans ancrage, le panneau « Calques de
# données » n'existe pas du tout sur le jardin de démonstration : ni la sonde ni
# une passe à l'œil ne peuvent l'atteindre. On ne rappelle pas le SPW ici — la
# grille cachée est justement ce que le vrai appel produirait, et le jardin de
# démonstration doit se remonter hors ligne.
if scene.geo["grid"].blank?
  grille = Array.new(24) { |r| Array.new(24) { |c| 151.0 + (23 - r) * 0.24 + Math.sin(c / 3.0) * 0.35 } }
  scene.update!(geo: scene.geo.merge("anchor" => { "x" => 185_400.0, "y" => 108_900.0 },
                                     "grid" => grille, "fetched_at" => Time.current.iso8601))
end

# ── La palette : douze specimens, rattachés au catalogue ──────────────────
# Le nom latin est celui de Planto : c'est LUI qui fait le lien, comme dans
# l'outil (tiroir pépinière). Les champs métier sont ceux d'un vrai chantier.
SPECIMENS = [
  { latin: "Castanea sativa", commun: "Châtaignier", strata: "canopy", qte: 6, densite: 0.02, prix: 3200,
    fournisseur: "Pépinière du Bocage", cond: "Racines nues 150/175", delai: "3 semaines",
    periode: "Novembre à mars", sol: "Trou 60×60, décompacté", protection: "Manchon anti-chevreuil",
    taille: "Formation hiver 1 an sur 3", arrosage: "20 L / semaine juin-août", soins: "Paillage annuel",
    productivite: "Fruits dès 8 ans", statut: "validated" },
  { latin: "Juglans regia", commun: "Noyer commun", strata: "canopy", qte: 3, densite: 0.015, prix: 4100,
    fournisseur: "Pépinière du Bocage", cond: "Conteneur 15 L", delai: "3 semaines",
    periode: "Novembre à février", sol: "Trou 80×80", protection: "Tuteur bipode",
    taille: "Aucune taille avant 5 ans", arrosage: "30 L / semaine la 1re année", soins: "Désherbage du pied",
    productivite: "Noix dès 6 ans", statut: "validated" },
  { latin: "Malus domestica", commun: "Pommier de plein vent", strata: "sub_canopy", qte: 8, densite: 0.04, prix: 2400,
    fournisseur: "Pépinière de la Semois", cond: "Demi-tige 8/10", delai: "1 mois",
    periode: "Novembre à mars", sol: "Trou 60×60 + compost mûr", protection: "Spirale anti-rongeur",
    taille: "Taille de formation 3 hivers", arrosage: "20 L / semaine", soins: "Badigeon argile au printemps",
    productivite: "Première récolte an 4", statut: "validated" },
  { latin: "Prunus avium", commun: "Merisier", strata: "sub_canopy", qte: 4, densite: 0.03, prix: 1900,
    fournisseur: "Pépinière de la Semois", cond: "Racines nues 120/150", delai: "1 mois",
    periode: "Décembre à février", sol: "Trou 50×50", protection: "Manchon",
    taille: "Jamais en hiver — juin", arrosage: "15 L / semaine", soins: "Surveiller la gommose",
    productivite: "Cerises an 5", statut: "proposed" },
  { latin: "Corylus avellana", commun: "Noisetier", strata: "shrub", qte: 24, densite: 0.25, prix: 950,
    fournisseur: "Pépinière du Bocage", cond: "Godet 3 L", delai: "2 semaines",
    periode: "Octobre à mars", sol: "Décompactage à la grelinette", protection: "Aucune",
    taille: "Recépage 1 brin sur 5", arrosage: "10 L / semaine", soins: "Paillage BRF",
    productivite: "Noisettes an 3", statut: "validated" },
  { latin: "Ribes nigrum", commun: "Cassissier", strata: "shrub", qte: 40, densite: 0.6, prix: 780,
    fournisseur: "Pépinière du Bocage", cond: "Godet 2 L", delai: "2 semaines",
    periode: "Octobre à mars", sol: "Paillage épais", protection: "Filet oiseaux an 2",
    taille: "1/3 des vieux bois chaque hiver", arrosage: "8 L / semaine", soins: "Compost au printemps",
    productivite: "Fruits an 2", statut: "validated" },
  { latin: "Sambucus nigra", commun: "Sureau noir", strata: "shrub", qte: 12, densite: 0.2, prix: 640,
    fournisseur: "Multiplication maison", cond: "Bouture racinée", delai: "—",
    periode: "Toute l'année hors gel", sol: "Aucune préparation", protection: "Aucune",
    taille: "Rabattre tous les 3 ans", arrosage: "Reprise seulement", soins: "Rien",
    productivite: "Fleurs an 2, baies an 3", statut: "validated" },
  { latin: "Symphytum officinale", commun: "Consoude officinale", strata: "herbaceous", qte: 60, densite: 2.0, prix: 320,
    fournisseur: "Multiplication maison", cond: "Éclat de racine", delai: "—",
    periode: "Mars à octobre", sol: "Aucune", protection: "Aucune",
    taille: "3 coupes par an pour le purin", arrosage: "Aucun après reprise", soins: "Rien",
    productivite: "Biomasse dès l'an 1", statut: "validated" },
  { latin: "Allium ursinum", commun: "Ail des ours", strata: "ground_cover", qte: 200, densite: 12.0, prix: 90,
    fournisseur: "Semences Le Biau Germe", cond: "Bulbes en vrac", delai: "1 semaine",
    periode: "Septembre à novembre", sol: "Sous couvert, humus frais", protection: "Aucune",
    taille: "—", arrosage: "Aucun", soins: "Ne pas piétiner au printemps",
    productivite: "Feuilles an 2", statut: "proposed" },
  { latin: "Fragaria vesca", commun: "Fraisier des bois", strata: "ground_cover", qte: 150, densite: 8.0, prix: 140,
    fournisseur: "Multiplication maison", cond: "Stolon raciné", delai: "—",
    periode: "Mars à mai", sol: "Aucune", protection: "Aucune",
    taille: "—", arrosage: "Reprise", soins: "Éclaircir les stolons",
    productivite: "Fraises an 1", statut: "validated" },
  { latin: "Actinidia arguta", commun: "Kiwaï", strata: "vine", qte: 4, densite: 0.05, prix: 2600,
    fournisseur: "Pépinière de la Semois", cond: "Conteneur 5 L", delai: "1 mois",
    periode: "Mars à avril", sol: "Trou 50×50, sol acide", protection: "Palissage sur câble",
    taille: "Taille d'été annuelle", arrosage: "25 L / semaine", soins: "Un mâle pour 5 femelles",
    productivite: "Fruits an 4", statut: "proposed" },
  { latin: "Helianthus tuberosus", commun: "Topinambour", strata: "root", qte: 30, densite: 1.5, prix: 60,
    fournisseur: "Multiplication maison", cond: "Tubercules", delai: "—",
    periode: "Février à avril", sol: "Butte, sol meuble", protection: "Aucune",
    taille: "—", arrosage: "Aucun", soins: "Contenir la colonie",
    productivite: "Récolte an 1", statut: "discarded" }
].freeze

palette_tool = design.tools.find_by(kind: "palette") || design.install_tool!(kind: "palette", creator: user)
palette_root = palette_tool.root_recording

items = SPECIMENS.map do |spec|
  species = Plant::Species.where("LOWER(TRIM(latin_name)) = ?", spec[:latin].downcase).first
  existing = design.recordings.active.where(recordable_type: "PaletteItem").preload(:recordable)
                   .find { |r| r.recordable.name == spec[:latin] }
  next existing.recordable if existing

  Recording.compose!(bucket: design, creator: user, parent: palette_root, title: spec[:commun],
                     recordable: PaletteItem.new(
                       name: spec[:latin], common_name: spec[:commun], strata: spec[:strata],
                       quantity: spec[:qte], target_density: spec[:densite], unit_price_cents: spec[:prix],
                       supplier: spec[:fournisseur], conditioning: spec[:cond], lead_time: spec[:delai],
                       planting_period: spec[:periode], soil_preparation: spec[:sol],
                       protection: spec[:protection], pruning: spec[:taille],
                       first_year_watering: spec[:arrosage], recurring_care: spec[:soins],
                       productivity: spec[:productivite], status: spec[:statut],
                       plant_species: species)).recordable
end

by_latin = items.index_by(&:name)

# ── Quatre patches, et leur composition ───────────────────────────────────
PATCHES = [
  { nom: "Verger haut", couleur: "#5b5781", etat: "validated",
    sommets: [ [ 0.08, 0.10 ], [ 0.44, 0.08 ], [ 0.46, 0.38 ], [ 0.10, 0.40 ] ],
    lignes: { "Castanea sativa" => 4, "Malus domestica" => 6, "Corylus avellana" => 10,
              "Ribes nigrum" => 18, "Symphytum officinale" => 24, "Fragaria vesca" => 60 } },
  { nom: "Lisière nord", couleur: "#3d7d42", etat: "validated",
    sommets: [ [ 0.52, 0.09 ], [ 0.90, 0.12 ], [ 0.88, 0.32 ], [ 0.54, 0.30 ] ],
    lignes: { "Sambucus nigra" => 8, "Corylus avellana" => 14, "Ribes nigrum" => 22,
              "Allium ursinum" => 120 } },
  { nom: "Coteau sud", couleur: "#b8851a", etat: "sketch",
    sommets: [ [ 0.14, 0.52 ], [ 0.58, 0.50 ], [ 0.60, 0.82 ], [ 0.16, 0.84 ] ],
    lignes: { "Juglans regia" => 3, "Prunus avium" => 4, "Symphytum officinale" => 36,
              "Fragaria vesca" => 90 } },
  { nom: "Tonnelle d'entrée", couleur: "#6e835f", etat: "sketch",
    sommets: [ [ 0.68, 0.46 ], [ 0.90, 0.48 ], [ 0.89, 0.66 ], [ 0.67, 0.64 ] ],
    lignes: { "Actinidia arguta" => 4, "Allium ursinum" => 80 } }
].freeze

patch_recordings = PATCHES.map do |spec|
  existing = scene_recording.children.active.where(recordable_type: "Patch").preload(:recordable)
                            .find { |r| r.recordable.name == spec[:nom] }
  recording = existing || Recording.compose!(
    bucket: design, creator: user, parent: scene_recording, title: spec[:nom],
    recordable: Patch.new(name: spec[:nom], color: spec[:couleur], state: spec[:etat], vertices: spec[:sommets]))

  spec[:lignes].each do |latin, quantite|
    item = by_latin[latin]
    next if item.nil?
    deja = recording.children.active.where(recordable_type: "PatchItem").preload(:recordable)
                    .any? { |r| r.recordable.palette_item_id == item.id }
    next if deja
    Recording.compose!(bucket: design, creator: user, parent: recording, title: nil,
                       recordable: PatchItem.new(palette_item: item, quantity: quantite))
  end
  recording
end

# ── Marqueurs : les arbres du verger haut sont posés au plan ──────────────
verger = patch_recordings.first
if verger.children.active.where(recordable_type: "PlantMarker").none?
  chataignier = by_latin["Castanea sativa"]
  pommier = by_latin["Malus domestica"]
  [ [ chataignier, 4, 0.14, 0.16 ], [ pommier, 6, 0.14, 0.30 ] ].each do |item, nombre, x0, y0|
    nombre.times do |i|
      Recording.compose!(bucket: design, creator: user, parent: verger, title: nil,
                         recordable: PlantMarker.new(number: i + 1, x: x0 + (i % 3) * 0.09,
                                                     y: y0 + (i / 3) * 0.07,
                                                     palette_item: item, species_name: item.name,
                                                     diameter_cm: item.strata == "canopy" ? 800 : 400))
    end
  end
end

# ── Deux annotations : une ouverte, une résolue ───────────────────────────
if scene_recording.children.active.where(recordable_type: "Annotation").none?
  Recording.compose!(bucket: design, creator: user, parent: scene_recording, title: "Zone humide",
                     recordable: Annotation.new(body: "Le bas du coteau reste gorgé d'eau jusqu'en mai — décaler la lisière de 3 m vers le haut.",
                                                x: 0.30, y: 0.78, resolved: false))
  Recording.compose!(bucket: design, creator: user, parent: scene_recording, title: "Accès tracteur",
                     recordable: Annotation.new(body: "Largeur de passage vérifiée sur place : 3,20 m, ça passe.",
                                                x: 0.62, y: 0.20, resolved: true))
end

# ── L'amont : analyse, méthodologie, entrevue, notes, sol ─────────────────
if design.recordings.active.where(recordable_type: "SiteAnalysis").none?
  Recording.compose!(bucket: design, creator: user, title: "Analyse de site",
                     recordable: SiteAnalysis.new(
                       water_access: "Source captée en pied de parcelle, débit estimé 0,4 L/s en été. Citerne 5 000 L à l'arrière de la grange.",
                       sections: {
                         "climat" => "Zone 7b. 850 mm/an, épisodes secs marqués en juillet depuis 2018.",
                         "microclimat" => "Coteau sud protégé du vent d'ouest par la haie existante ; gel tardif rare en haut de parcelle, poche froide en bas.",
                         "geomorphologie" => "Pente régulière 8 %, exposition sud-sud-ouest, schiste affleurant sur le tiers haut.",
                         "eau" => "Source pérenne + ruissellement de la voirie à l'est. Aucun point de stagnation hors bas de parcelle.",
                         "sol" => "Limono-caillouteux, pH 6,2, 3,1 % de matière organique. Compaction à 25 cm sur l'ancienne prairie de fauche.",
                         "vegetation" => "Prairie de fauche, haie relictuelle (aubépine, prunellier, noisetier), deux merisiers isolés.",
                         "bati" => "Grange en pierre au nord, toiture 120 m² récupérable pour l'eau.",
                         "acces" => "Chemin agricole 3,20 m depuis la voirie, portail à élargir."
                       }))
end

# Les `node_key` sont ceux de la trame Semisto portée du legacy — chemins
# « étape/sous-section/item », validés par DesignMethodology.
TRAME = [
  [ "observation/promenade-sensible/prise-de-contact", "done", "Première rencontre sur place — 12 avril" ],
  [ "observation/promenade-sensible/prise-de-notes", "done", "Carnet rempli côté coteau" ],
  [ "observation/entrevue/questionnaire", "done", "Attentes du porteur écrites et relues avec lui" ],
  [ "observation/releve/analyse-de-sol", "done", "Trois échantillons partis au labo de Gembloux" ],
  [ "observation/releve/plan-subjectif", "todo", "Relevé topographique fin à faire au niveau laser" ],
  [ "observation/promenade-sensible/captation", "todo", "Photos du printemps à refaire, celles d'hiver ne montrent rien" ]
].freeze
TRAME.each do |cle, statut, note|
  next if design.recordings.active.where(recordable_type: "MethodologyItem").preload(:recordable)
                .any? { |r| r.recordable.node_key == cle }
  Recording.compose!(bucket: design, creator: user, title: "Méthodologie #{cle}",
                     recordable: MethodologyItem.new(node_key: cle, status: statut, notes: note))
end

if design.recordings.active.where(recordable_type: "Interview").none?
  Recording.compose!(bucket: design, creator: user, title: "Entrevue du porteur",
                     recordable: Interview.new(
                       notes: "Famille de quatre, deux enfants de 6 et 9 ans. Le porteur cuisine, la porteuse jardine peu mais veut apprendre. Deux week-ends par mois disponibles.",
                       responses: {
                         "motivation" => "Nourrir la famille et transmettre quelque chose aux enfants.",
                         "temps_disponible" => "Deux week-ends par mois, plus les vacances scolaires.",
                         "budget" => "8 000 € sur deux saisons.",
                         "gouts" => "Petits fruits surtout. Pas d'olives ni d'exotiques.",
                         "animaux" => "Six poules déjà là, un projet de ruches en an 3.",
                         "horizon" => "Récolter quelque chose dès la deuxième année."
                       }))
end

if design.recordings.active.where(recordable_type: "ObservationNote").none?
  [ [ "Fourmilière importante au pied du merisier — signe de sol sec et bien drainé.", 50.3281, 4.8792 ],
    [ "Traces de chevreuil le long de la haie nord : protection obligatoire sur les jeunes plants.", 50.3285, 4.8801 ],
    [ "Ancien tas de fumier repéré au coin nord-est, terre très noire sur 4 m².", nil, nil ] ].each_with_index do |(texte, lat, lng), i|
    Recording.compose!(bucket: design, creator: user, title: "Note de terrain #{i + 1}",
                       recordable: ObservationNote.new(body: texte, captured_at: (12 - i).days.ago,
                                                       latitude: lat, longitude: lng))
  end
end

if design.recordings.active.where(recordable_type: "SoilSample").none?
  [ [ 30, "Haut de parcelle", "received", false, { "ph" => "6,2", "matiere_organique" => "3,1 %", "argile" => "18 %", "cec" => "11,4" } ],
    [ 60, "Bas de parcelle", "sent", false, {} ],
    [ 30, "Bord de voirie", "received", true, { "ph" => "7,4", "plomb" => "148 mg/kg", "zinc" => "310 mg/kg" } ] ].each_with_index do |(profondeur, lieu, statut, pollue, resultats), i|
    Recording.compose!(bucket: design, creator: user, title: "Échantillon #{i + 1}",
                       recordable: SoilSample.new(depth_cm: profondeur, location_label: lieu,
                                                  lab_status: statut, pollutant_flag: pollue,
                                                  results: resultats))
  end
end

# ── Un devis en brouillon, tiré de la palette ─────────────────────────────
if design.recordings.active.where(recordable_type: "Quote").none?
  quote_recording = Recording.compose!(bucket: design, creator: user,
                                       title: "Devis — Jardin-forêt du Coteau",
                                       recordable: Quote.new(version: 1, status: "draft", vat_rate: "21",
                                                             valid_until: 60.days.from_now.to_date))
  [ [ "Châtaignier (Castanea sativa) — racines nues 150/175", 4, "plants", 3200 ],
    [ "Pommier de plein vent (Malus domestica) — demi-tige 8/10", 6, "plants", 2400 ],
    [ "Noisetier (Corylus avellana) — godet 3 L", 24, "plants", 950 ],
    [ "Cassissier (Ribes nigrum) — godet 2 L", 40, "plants", 780 ],
    [ "Consoude officinale — éclats de racine", 60, "plants", 320 ],
    [ "Préparation du sol à la dent d'ameublement", 1, "forfait", 68000 ],
    [ "Plantation encadrée (2 journées, 3 personnes)", 6, "journées-homme", 24000 ],
    [ "Paillage BRF — fourniture et épandage", 24, "m³", 4200 ] ].each_with_index do |(libelle, qte, unite, prix), i|
    Recording.compose!(bucket: design, creator: user, parent: quote_recording, title: libelle,
                       recordable: QuoteLine.new(description: libelle, quantity: qte, unit: unite,
                                                 unit_price_cents: prix, position: i))
  end
end

# ── Une version du plan ───────────────────────────────────────────────────
if design.recordings.active.where(recordable_type: "DesignVersion").none?
  patches = scene_recording.children.active.where(recordable_type: "Patch").preload(:recordable)
  # Sous la SCÈNE : une version fige un plan, la timeline les lit par le parent.
  # Composée à la racine, elle existait sans qu'aucun écran ne la montre — c'est
  # ce que la garde de spine refuse désormais (ISC-565).
  Recording.compose!(bucket: design, creator: user, parent: scene_recording,
                     title: "Avant présentation au porteur",
                     recordable: DesignVersion.new(
                       kind: "named", note: "État montré au porteur le 12 juillet, avant le déplacement de la lisière.",
                       snapshot: { "patches" => patches.map { |r| { "name" => r.recordable.name, "vertices" => r.recordable.vertices } } },
                       metrics: { "patches" => patches.size, "area_m2" => 1840, "plants" => 512 }))
end

# ── Le suivi de vie : le verger haut est planté ───────────────────────────
if design.recordings.active.where(recordable_type: "PlantRecord").none?
  marqueurs = verger.children.active.where(recordable_type: "PlantMarker").preload(:recordable).first(6)
  design.update!(design_planted_on: Date.new(Date.current.year - 2, 11, 18))
  marqueurs.each_with_index do |marqueur, i|
    statut = i == 4 ? "dead" : (i == 3 ? "struggling" : "alive")
    record = Recording.compose!(bucket: design, creator: user, title: marqueur.recordable.species_name,
                                recordable: PlantRecord.new(plant_marker_id: marqueur.recordable_id,
                                                            palette_item_id: marqueur.recordable.palette_item_id,
                                                            status: statut,
                                                            health_score: [ 100, 95, 88, 45, 0, 92 ][i],
                                                            notes: [ "Reprise franche", "Belle pousse", "Un peu chétif",
                                                                     "Concurrence de la prairie, à dégager", "Sec de l'été 2025, à remplacer",
                                                                     "Rien à signaler" ][i]))
    next unless i < 2
    Recording.compose!(bucket: design, creator: user, parent: record, title: "Paillage",
                       recordable: Intervention.new(happened_on: 8.months.ago.to_date, kind: "mulching",
                                                    notes: "Paillage BRF 15 cm au pied.",
                                                    plant_record_id: record.recordable_id))
  end
  Recording.compose!(bucket: design, creator: user, title: "Visite de suivi",
                     recordable: FollowUpVisit.new(happened_on: 3.months.ago.to_date, kind: "annual",
                                                   notes: "Reprise 5 sur 6. Le sec de juillet a eu un châtaignier. Prairie à faucher deux fois par an autour des jeunes plants."))
end

puts "Projet ##{design.id} — #{design.name}"
puts "  #{design.recordings.active.group(:recordable_type).count.sort.to_h.inspect}"
puts "  éditeur : /conceptio/designs/#{design.id}/conception"
