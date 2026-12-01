# 2026-11-04 — l'accueil vivant de l'Espace Membre (refonte « forêt
# comestible »). Les petits gestes de présentation de la scène, des billets et
# des strates ; la lecture des données vit dans `MySemisto::Home`.
module MySemistoHomeHelper
  # Un ciel étoilé stable (mêmes étoiles à chaque visite) : [x %, y %, délai s].
  def my_semisto_home_stars
    @my_semisto_home_stars ||= begin
      rng = Random.new(20261104)
      Array.new(64) { [ rng.rand(1.0..99.0).round(1), rng.rand(1.0..58.0).round(1), rng.rand(0.0..4.0).round(1) ] }
    end
  end

  # « Samedi, on se retrouve pour Welcome Day. » quand le prochain rendez-vous
  # tombe dans la semaine.
  def my_semisto_home_next_line(ticket)
    day = ticket.starts_at.to_date
    when_text =
      if day == Date.current then t("my_semisto.home.next.today")
      elsif day == Date.current + 1 then t("my_semisto.home.next.tomorrow")
      else l(day, format: "%A").capitalize
      end
    t("my_semisto.home.next.line", when: when_text, name: ticket.activity.name)
  end

  # Compte à rebours d'un billet.
  def my_semisto_home_countdown(ticket)
    return t("my_semisto.home.tickets.ongoing") if ticket.ongoing && (ticket.starts_at.nil? || ticket.starts_at.to_date > Date.current)
    day = (ticket.starts_at || ticket.activity.academy_first_day)&.to_date
    return nil unless day
    days = (day - Date.current).to_i
    return t("my_semisto.home.tickets.today") if days <= 0
    return t("my_semisto.home.tickets.tomorrow") if days == 1
    t("my_semisto.home.tickets.in_days", count: days)
  end

  # « 9h30 à 16h », « 9h30 » sans fin connue ; nil sans séance.
  def my_semisto_home_hours(ticket)
    return nil unless ticket.starts_at
    from = my_semisto_home_clock(ticket.starts_at)
    to = ticket.ends_at && ticket.ends_at.to_date == ticket.starts_at.to_date ? my_semisto_home_clock(ticket.ends_at) : nil
    to ? t("my_semisto.home.tickets.hours", from: from, to: to) : from
  end

  def my_semisto_home_clock(time)
    time = time.in_time_zone
    time.min.zero? ? "#{time.hour}h" : "#{time.hour}h#{format("%02d", time.min)}"
  end

  # Où mène chaque strate : ce qui la fait pousser.
  def my_semisto_home_strate_path(strate)
    case strate.key
    when :canopee then my_semisto_academy_trainer? ? my_semisto_path("/trainer") : my_semisto_path("/notebooks")
    when :arbustes then my_semisto_path("/missions")
    # 2026-11-04 — les herbacées s'ouvrent sur l'herbier : un tampon par activité vécue.
    when :herbacees then my_semisto_path("/herbarium")
    else my_semisto_path("/academy")
    end
  end

  def my_semisto_home_strate_detail(strate)
    base = "my_semisto.home.strates.#{strate.key}"
    return t("#{base}.next") if strate.detail_key == :next
    return t("#{base}.count", count: strate.count) unless strate.key == :arbustes

    parts = []
    parts << t("#{base}.missions", count: strate.detail_args[:missions]) if strate.detail_args[:missions].positive?
    parts << t("#{base}.listings", count: strate.detail_args[:listings]) if strate.detail_args[:listings].positive?
    parts.join(" · ")
  end

  # Les graines du bocal : une par Semos (au plus SEEDS), empilées du fond vers
  # le haut, toujours aux mêmes places. [x, y, rotation, teinte 1..4].
  SEEDS = 42

  def my_semisto_home_seeds(balance_cents)
    count = [ (balance_cents.to_i / 100.0).ceil, SEEDS ].min
    return [] unless count.positive?
    rng = Random.new(826)
    Array.new(count) do |i|
      row, col = i.divmod(6)
      x = 62 + col * 15 + (row.odd? ? 7 : 0) + rng.rand(-3..3)
      y = 198 - row * 10 + rng.rand(-2..2)
      [ x, y, rng.rand(-40..40), (i % 4) + 1 ]
    end
  end

  # Un visage : la photo, sinon les initiales sur la couleur stable du membre.
  # La couleur passe par une variable CSS (pas de couleur écrite dans la vue).
  def my_semisto_home_face(member, css: nil)
    content_tag(:span, class: [ "mh-face", css ].compact.join(" "), style: "background: #{my_semisto_avatar_color(member)}", title: member.name) do
      if member.avatar_image.attached?
        image_tag(url_for(member.avatar_image), alt: "")
      else
        my_semisto_initials(member)
      end
    end
  end
end
