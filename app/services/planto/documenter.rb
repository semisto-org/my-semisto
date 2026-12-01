# ISC-1492→1495 — Nova documente une fiche SUR PREUVES.
#
# L'ancien geste demandait à un LLM des valeurs de mémoire, avec une « source »
# qu'il déclarait lui-même : rien ne garantissait qu'elle existait. Ici le code
# va chercher les pages (Planto::Sources), et Jev — un modèle qui ne génère rien
# et juge ce qu'on lui montre — y lit chaque critère :
#
# - valeurs à vocabulaire fermé (port, feuillage, sol, cycle, fertilité) : une
#   question Choice, avec toujours l'issue « la source ne le dit pas » ;
# - listes (exposition, parties comestibles, services) : une Noul par valeur ;
# - nombres (hauteur, emprise, zone USDA) : Jev ne produit AUCUN chiffre. Le
#   code relève dans le texte les passages chiffrés, Jev désigne celui qui
#   répond (il compte et compare mal les nombres — docs TypeSafe, « jaggedness ») ;
# - mois de récolte : Jev désigne la phrase, le code y lit les mois.
#
# Chaque source est jugée séparément (un état court et d'un seul tenant juge
# mieux qu'une compilation), puis le code confronte les sources : la plus sûre
# l'emporte, une contradiction franche entre deux sources divise sa confiance.
# Rien n'est écrit dans la fiche : tout devient Plant::Suggestion, avec la
# valeur, la confiance, l'URL et l'extrait qui la prouvent.
module Planto
  class Documenter
    # En dessous, on se tait : une proposition fragile coûte une relecture.
    FILL_MIN = 0.6
    # Contredire une valeur déjà connue exige bien plus de certitude.
    CORRECTION_MIN = 0.9
    NOUL_MIN = 0.7
    NOT_STATED = "not_stated"
    MAX_LINES = 240

    PLANT = "the plant named in `plant`"

    CHOICES = {
      "plant_type" => [ "Which growth form best describes #{PLANT} at maturity, according to `lines`?", {
        "tree" => "A woody plant with a single trunk, typically taller than 5 m.",
        "shrub" => "A woody plant with several stems, roughly 1.5 to 5 m tall.",
        "small-shrub" => "A woody plant with several stems, under about 1.5 m tall.",
        "climber" => "A plant that climbs, scrambles or twines on supports (vine, liana).",
        "herbaceous" => "A non-woody plant (herb, perennial, annual, bulb, fern, grass).",
        "ground-cover" => "A low plant whose main habit is to spread horizontally and carpet the ground." } ],
      "foliage_type" => [ "What kind of foliage does #{PLANT} have, according to `lines`?", {
        "deciduous" => "Loses all its leaves in winter.",
        "evergreen" => "Keeps green leaves all year round.",
        "semi-evergreen" => "Keeps part of its leaves in mild winters.",
        "marcescent" => "Dead leaves stay attached through winter." } ],
      "soil_moisture" => [ "Which soil moisture does #{PLANT} prefer, according to `lines`?", {
        "dry" => "Dry or very well-drained soils; drought tolerant.",
        "moist" => "Moist but well-drained soils.",
        "wet" => "Wet soils, damp ground, stream banks.",
        "waterlogged" => "Waterlogged soils, bogs, standing water." } ],
      "life_cycle" => [ "What is the life cycle of #{PLANT}, according to `lines`?", {
        "annual" => "Completes its life cycle in one year.",
        "biennial" => "Lives two years, flowering in the second.",
        "perennial" => "Lives more than two years (includes all trees and shrubs)." } ],
      "fertility" => [ "How does #{PLANT} set fruit, according to `lines`?", {
        "self-fertile" => "A single plant sets fruit with its own pollen (hermaphrodite and self-fertile).",
        "partially-self-fertile" => "Sets some fruit alone, but more with a pollination partner.",
        "self-sterile" => "Hermaphrodite flowers, but needs pollen from another plant or cultivar.",
        "dioecious" => "Separate male and female plants." } ]
    }.freeze

    LISTS = {
      "exposures" => {
        "sun" => "grows well in full sun (no shade)",
        "partial-shade" => "grows well in partial shade, semi-shade or light woodland",
        "shade" => "grows well in full or deep shade" },
      "edible_parts" => {
        "fruit" => "has edible fruit", "flower" => "has edible flowers", "leaf" => "has edible leaves",
        "seed" => "has edible seeds or nuts", "root" => "has edible roots, tubers or bulbs",
        "bark" => "has edible inner bark", "sap" => "has edible sap (sugar, syrup, drink)",
        "stem" => "has edible young shoots or stems" },
      "eco_services_provided" => {
        "mellifere" => "is a good nectar or pollen source for bees",
        "nitrogen" => "fixes atmospheric nitrogen",
        "windbreak" => "is used as a windbreak or hedge",
        "ground-cover" => "is used as a ground cover that suppresses weeds",
        "beneficial-insects" => "attracts beneficial insects such as hoverflies or ladybirds",
        "birds" => "provides food or shelter for birds and wildlife",
        "organic-matter" => "produces abundant biomass used as mulch or compost",
        "erosion-control" => "is used to stabilise soil or control erosion",
        "minerals" => "is described as a dynamic accumulator of minerals",
        "light-shade" => "is used to give light shade to other plants",
        "pioneer" => "is a pioneer species that colonises bare or disturbed ground",
        "cross-pollination" => "is used as a pollinator for other cultivars",
        "ornamental" => "is grown as an ornamental" }
    }.freeze

    LINE_QUESTIONS = {
      "plant_type" => "the growth form or habit of the plant (tree, shrub, climber, herb…)",
      "foliage_type" => "whether the plant is deciduous or evergreen",
      "soil_moisture" => "the soil moisture the plant prefers",
      "life_cycle" => "whether the plant is annual, biennial or perennial",
      "fertility" => "how the plant is pollinated or sets fruit (sexes, self-fertility)",
      "exposures" => "how much sun or shade the plant tolerates",
      "edible_parts" => "which parts of the plant are edible",
      "eco_services_provided" => "what the plant does for other organisms (bees, nitrogen, wildlife, hedges…)",
      "harvest_months" => "when the edible parts (fruit, seeds, leaves…) ripen or are harvested"
    }.freeze

    NUMBER = /(\d+(?:[.,]\d+)?)(?:\s*(?:–|-|to)\s*(\d+(?:[.,]\d+)?))?\s*(m|metres|meters|cm|centimetres|centimeters|ft|feet|foot)\b/i
    ZONE = /(?:USDA[^.\n]{0,30}?zones?|hardiness zones?|hardy (?:to|in) zones?|zones?)\s*:?\s*(\d{1,2})[ab]?(?:\s*(?:-|–|to|through)\s*(\d{1,2})[ab]?)?/i
    MONTHS = { "jan" => /\bjan(uary|vier)?\b/i, "feb" => /\bfeb(ruary)?\b|\bf[ée]vr(ier)?\b/i, "mar" => /\bmar(ch|s)\b/i,
               "apr" => /\bapr(il)?\b|\bavril\b/i, "may" => /\bmay\b|\bmai\b/i, "jun" => /\bjune?\b|\bjuin\b/i,
               "jul" => /\bjuly?\b|\bjuillet\b/i, "aug" => /\baug(ust)?\b|\bao[ûu]t\b/i, "sep" => /\bsept?(ember)?\b|\bseptembre\b/i,
               "oct" => /\boct(ober|obre)?\b/i, "nov" => /\bnov(ember|embre)?\b/i, "dec" => /\bdec(ember)?\b|\bd[ée]cembre\b/i }.freeze

    Finding = Data.define(:value, :confidence, :excerpt)

    def initialize(documentation, client: nil, sources: nil)
      @documentation = documentation
      @species = documentation.species
      @client = client
      @sources = sources
    end

    def run
      @documentation.update!(status: "running", started_at: Time.current, sources: [], error: nil)
      client = @client || TypeSafe::Client.new
      # 1. Lire les pages, une à une (≈ 1 s chacune) : la fiche voit chaque source arriver.
      pages = (@sources || Sources.for(@species)).filter_map do |key, name, fetch|
        entry = step(key: key, name: name, status: "reading")
        page = fetch.call
        if page.nil?
          step(entry, status: "missing")
          next
        end

        [ step(entry, status: "judging", url: page.url, chars: page.text.length), page ]
      rescue Sources::Unavailable => e
        step(entry, status: "unavailable", error: e.message)
        nil
      end
      # 2. Jev juge toutes les sources EN MÊME TEMPS : sa latence varie de 1 à 50 s
      # d'une requête à l'autre (mesuré le 2026-09-28), l'attente ne s'additionne
      # plus. Les fils ne touchent pas la base ; la fiche est mise à jour ici, dans
      # l'ordre où les verdicts reviennent.
      done = Queue.new
      threads = pages.map do |entry, page|
        Thread.new do
          # Chaque fil passe par l'executor de Rails, et le fil principal libère
          # le verrou de chargement pendant qu'il attend : sans ça, un fil qui
          # charge une constante attend le principal, qui l'attend — interblocage.
          Rails.application.executor.wrap { done << [ entry, page, judge(client, page) ] }
        rescue TypeSafe::Error => e
          done << [ entry, page, e ]
        rescue StandardError => e
          done << [ entry, page, TypeSafe::Error.new("#{e.class} : #{e.message}".truncate(200)) ]
        end
      end
      judged = []
      threads.size.times do
        entry, page, result = ActiveSupport::Dependencies.interlock.permit_concurrent_loads { done.pop }
        raise result if result.is_a?(TypeSafe::MissingKey)

        if result.is_a?(TypeSafe::Error)
          step(entry, status: "error", error: result.message)
        else
          step(entry, status: "done", found: result.transform_values(&:value))
          judged << [ page, result ]
        end
      end
      threads.each(&:join)
      finish!(judged)
    rescue TypeSafe::MissingKey
      fail!(I18n.t("planto.documentation.errors.missing_key"))
    rescue StandardError => e
      fail!(I18n.t("planto.documentation.errors.unexpected", message: e.message.truncate(160)))
      raise
    end

    # --- Jev, source par source ---------------------------------------------

    def judge(client, page)
      lines = split_lines(page.text)
      heights = number_candidates(page.text)
      zones = zone_candidates(page.text)
      state = { plant: @species.latin_name, source: page.name,
                lines: lines.each_with_index.map { |l, i| "#{line_id(i)}| #{l}" }.join("\n") }
      answers = client.ask(state: state, questions: questions(lines.size, heights, zones))["answers"] || {}
      read(answers, lines, heights, zones)
    end

    def questions(line_count, heights, zones)
      q = {}
      CHOICES.each do |field, (instructions, options)|
        q[field] = { type: "choice", instructions: instructions,
                     criteria: options.merge(NOT_STATED => "`lines` do not give enough information to decide.") }
      end
      LISTS.each do |field, values|
        values.each do |key, meaning|
          q["#{field}.#{key}"] = { type: "noul", instructions: "According to `lines`, #{PLANT} #{meaning}.",
                                   criteria: { true: "`lines` state it or clearly imply it.",
                                               false: "`lines` say otherwise, or do not say it." } }
        end
      end
      line_options = (0...line_count).to_h { |i| [ line_id(i), nil ] }.merge("none" => "No line addresses this.")
      LINE_QUESTIONS.each do |field, topic|
        q["#{field}.line"] = { type: "choice", instructions: "Which line of `lines` best states #{topic} for #{PLANT}?",
                               criteria: line_options }
      end
      if heights.any?
        options = heights.to_h { |c| [ c[:id], c[:snippet] ] }.merge("none" => "None of the candidates gives this measure.")
        q["height_max_cm"] = { type: "choice", criteria: options,
                               instructions: "Which candidate gives the maximum HEIGHT that the whole plant (not a leaf, flower or fruit) reaches at maturity? In the phrasing 'growing to X by Y', X is the height." }
        q["spread_max_cm"] = { type: "choice", criteria: options,
                               instructions: "Which candidate gives the maximum WIDTH (spread) of the whole plant at maturity? In the phrasing 'growing to X by Y', Y is the width." }
      end
      if zones.any?
        q["hardiness"] = { type: "choice", instructions: "Which candidate gives the USDA hardiness zone range of #{PLANT}? Ignore UK or European zone systems.",
                           criteria: zones.to_h { |c| [ c[:id], c[:snippet] ] }.merge("none" => "None of the candidates is a USDA hardiness zone for this plant.") }
      end
      q
    end

    def read(answers, lines, heights, zones)
      found = {}
      excerpt = lambda do |field|
        id = answers.dig("#{field}.line", "choice")
        idx = id.to_s.delete_prefix("S").to_i if id.to_s.start_with?("S")
        idx ? lines[idx] : nil
      end

      CHOICES.each_key do |field|
        a = answers[field] or next
        next if a["choice"] == NOT_STATED

        found[field] = Finding.new(value: a["choice"], confidence: a["confidence"].to_f, excerpt: excerpt.(field))
      end

      LISTS.each do |field, values|
        probs = values.keys.to_h { |key| [ key, answers.dig("#{field}.#{key}", "noul").to_f ] }
        chosen = probs.select { |_, p| p >= NOUL_MIN }
        next if chosen.empty?

        found[field] = Finding.new(value: chosen.keys, confidence: chosen.values.min, excerpt: excerpt.(field))
      end

      { "height_max_cm" => heights, "spread_max_cm" => heights }.each do |field, candidates|
        a = answers[field] or next
        c = candidates.find { |cand| cand[:id] == a["choice"] } or next
        found[field] = Finding.new(value: c[:cm], confidence: a["confidence"].to_f, excerpt: c[:context])
      end

      if (a = answers["hardiness"]) && (c = zones.find { |cand| cand[:id] == a["choice"] })
        found["hardiness"] = Finding.new(value: "zone-#{c[:zone]}", confidence: a["confidence"].to_f, excerpt: c[:context])
      end

      if (line = excerpt.("harvest_months")) && (months = months_in(line)).any?
        found["harvest_months"] = Finding.new(value: months, confidence: answers.dig("harvest_months.line", "confidence").to_f,
                                              excerpt: line)
      end
      found
    end

    # --- Ce que le code prépare pour Jev ------------------------------------

    def line_id(i) = format("S%03d", i)

    def split_lines(text)
      text.split(/(?<=[.!?])\s+(?=[A-Z0-9«"(])|\n+/).map(&:strip).reject { |l| l.length < 3 }
          .map { |l| l.truncate(400) }.first(MAX_LINES)
    end

    def number_candidates(text)
      seen = {}
      text.to_enum(:scan, NUMBER).map { Regexp.last_match }.filter_map do |m|
        low = m[1].tr(",", ".").to_f
        high = m[2]&.tr(",", ".")&.to_f
        unit = m[3].downcase
        factor = unit.start_with?("c") ? 1 : unit.start_with?("f") ? 30.48 : 100
        cm = ((high || low) * factor).round
        next if cm <= 0 || cm > 15_000

        context = sentence_around(text, m.begin(0), m.end(0))
        next if seen[[ cm, context ]]

        seen[[ cm, context ]] = true
        { cm: cm, context: context, snippet: "…#{context}… [value: #{m[0]}]" }
      end.first(40).each_with_index.map { |c, i| c.merge(id: "H#{i}") }
    end

    def zone_candidates(text)
      text.to_enum(:scan, ZONE).map { Regexp.last_match }.filter_map do |m|
        before = text[[ m.begin(0) - 12, 0 ].max...m.begin(0)]
        next if before.match?(/\bUK\b|europ/i) || m[0].match?(/\bUK\b/)

        zone = m[1].to_i
        next unless zone.between?(1, 13)

        context = sentence_around(text, m.begin(0), m.end(0))
        { zone: zone, context: context, snippet: "…#{context}… [zone: #{m[0]}]" }
      end.uniq { |c| [ c[:zone], c[:context] ] }.first(20).each_with_index.map { |c, i| c.merge(id: "Z#{i}") }
    end

    # La phrase qui porte un passage : c'est elle qu'on montre en preuve — un
    # extrait coupé au milieu d'un mot (« otes. Description… ») ne prouve rien.
    # Bornée à ~220 caractères de part et d'autre quand le texte n'a pas de point.
    def sentence_around(text, from, to)
      head = text.rindex(/[.!?\n]\s/, from)
      start = head && from - head < 220 ? head + 2 : [ from - 120, 0 ].max
      tail = text.index(/[.!?](\s|\z)|\n/, to)
      stop = tail && tail - to < 220 ? tail + 1 : [ to + 120, text.length ].min
      text[start...stop].gsub(/\s+/, " ").strip
    end

    # Les mois d'une phrase de récolte. Chez PFAF la même phrase dit aussi la
    # floraison (« in flower from April to May, and the seeds ripen from July to
    # August ») : on ne lit donc qu'après le mot qui parle de maturité.
    def months_in(line)
      tail = line[/(ripen|harvest|picked|gathered|récolt|matur|cueill)\w*.*\z/im] || line
      hits = MONTHS.filter_map { |key, re| (m = tail.match(re)) && [ key, m.begin(0) ] }.sort_by(&:last).map(&:first)
      return [] if hits.empty?

      keys = Plant::Vocabulary::MONTH_KEYS
      if hits.size == 2 && tail.match?(/\b(to|until|through|à|au)\b|[–-]/i)
        from, to = keys.index(hits[0]), keys.index(hits[1])
        span = from <= to ? (from..to).to_a : (from..11).to_a + (0..to).to_a
        return span.map { keys[_1] }
      end
      hits
    end

    # --- Les sources confrontées, puis les propositions ---------------------

    def finish!(judged)
      created = propose(judged)
      ok = @documentation.sources.any? { _1["status"] == "done" }
      errored = @documentation.sources.any? { _1["status"] == "error" }
      if !ok && errored
        fail!(I18n.t("planto.documentation.errors.jev_unavailable"))
      else
        @documentation.update!(status: "done", suggestions_count: created, finished_at: Time.current)
        if created.positive?
          Event.create!(actor: User.nova, target: @species, action: "planto.suggested",
                        details: { count: created, requested_by: @documentation.requested_by_id })
        end
      end
    end

    def propose(judged)
      Plant::Suggestion::FIELDS.sum do |field|
        options = judged.filter_map { |page, findings| (f = findings[field]) && [ page, f ] }
        next 0 if options.empty?

        page, best = options.max_by { |_, f| f.confidence }
        confidence = best.confidence
        # Deux sources sûres d'elles qui disent autre chose : la proposition passe
        # quand même (la contradiction est une information pour la relecture), mais
        # sa confiance divisée la tient hors de « Tout accepter ».
        dissent = LISTS.key?(field) ? [] : options.select { |_, f| f.confidence >= FILL_MIN && !same?(field, f.value, best.value) }
        confidence *= 0.5 if dissent.any?
        alternatives = dissent.map { |p, f| { "source" => p.name, "url" => p.url, "value" => f.value, "confidence" => f.confidence.round(3) } }
        store(field, best.value, confidence, page, best.excerpt, certainty: best.confidence, alternatives: alternatives) ? 1 : 0
      end
    end

    KNOWLEDGE_NAMES = { "height_max_cm" => "height", "spread_max_cm" => "spread" }.freeze

    # `certainty` = ce que Jev a lu dans la meilleure source (décide du seuil) ;
    # `confidence` = ce qu'on affiche, réduit si une autre source contredit.
    def store(field, value, confidence, page, excerpt, certainty: confidence, alternatives: [])
      return false if @species.suggestions.pending.exists?(field: field)
      return false if rejected_before?(field, value)

      known = Plant::Knowledge.known?(@species, KNOWLEDGE_NAMES.fetch(field, field))
      if known
        # ISC-1495 — corriger, oui, mais seulement une valeur simple franchement
        # contredite : une liste « incomplète » n'est pas une liste fausse.
        return false if LISTS.key?(field) || field == "harvest_months"
        return false if certainty < CORRECTION_MIN || same?(field, @species[field], value)

        kind = "correction"
      else
        return false if certainty < FILL_MIN

        kind = "fill"
      end

      Plant::Suggestion.create!(
        target: @species, field: field, value: value, kind: kind, confidence: confidence.round(3),
        previous_value: known ? @species[field] : nil, source: page.name, source_url: page.url,
        excerpt: excerpt.to_s.truncate(600).presence, alternatives: alternatives,
        proposed_by: User.nova, documentation: @documentation
      )
      true
    rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
      false
    end

    def rejected_before?(field, value)
      @species.suggestions.where(status: "rejected", field: field).any? { same?(field, _1.value, value) }
    end

    def same?(field, a, b)
      case field
      when "height_max_cm", "spread_max_cm"
        a.to_i.positive? && b.to_i.positive? && (a.to_i - b.to_i).abs <= 0.3 * [ a.to_i, b.to_i ].max
      when "hardiness" then Plant::Vocabulary.canonical_zone(a.to_s) == Plant::Vocabulary.canonical_zone(b.to_s)
      when *LISTS.keys, "harvest_months" then Array(a).map(&:to_s).sort == Array(b).map(&:to_s).sort
      else a.to_s == b.to_s
      end
    end

    # --- Progression (la fiche la suit en direct) ---------------------------

    def step(entry = nil, **attrs)
      sources = @documentation.sources.dup
      if entry
        index = sources.index { _1["key"] == entry["key"] }
        sources[index] = entry.merge(attrs.stringify_keys)
      else
        entry = attrs.stringify_keys
        sources << entry
      end
      @documentation.update!(sources: sources)
      sources.find { _1["key"] == entry["key"] }
    end

    def fail!(message)
      @documentation.update!(status: "failed", error: message, finished_at: Time.current)
    end
  end
end
