# Priorité 7 — fabrique d'extraits CODA synthétiques (Febelfin v2, lignes de 128
# caractères) pour les tests : jamais de vrai relevé bancaire dans le dépôt.
module CodaTestHelper
  IBAN = "BE26112233445529".freeze

  # movements : [{ date:, amount_cents:, name:, account:, communication:, structured: }]
  def coda_text(movements, old_balance_cents: 0, start: Date.new(2026, 10, 1), finish: Date.new(2026, 10, 23), iban: IBAN)
    lines = []
    lines << coda_line("0", 5 => coda_date(finish), 60 => "TRIOBEBB")
    lines << coda_line("12", 2 => "001", 5 => iban, 39 => "EUR", 42 => coda_amount(old_balance_cents), 58 => coda_date(start))
    movements.each_with_index do |m, i|
      seq = format("%04d", i + 1)
      comm = m[:structured] ? "101#{m[:communication]}" : m[:communication].to_s
      lines << coda_line("21", 2 => seq, 6 => "0000", 31 => coda_amount(m[:amount_cents]), 47 => coda_date(m[:date]),
                         53 => "00150000", 61 => (m[:structured] ? "1" : "0"), 62 => comm[0, 53], 115 => coda_date(m[:date]))
      lines << coda_line("22", 2 => seq, 6 => "0000", 10 => (m[:structured] ? "" : comm[53, 53].to_s))
      lines << coda_line("23", 2 => seq, 6 => "0000", 10 => "#{m[:account]} EUR", 47 => m[:name].to_s)
    end
    new_balance = old_balance_cents + movements.sum { |m| m[:amount_cents] }
    lines << coda_line("8", 41 => coda_amount(new_balance), 57 => coda_date(finish))
    lines << coda_line("9")
    lines.join("\r\n") + "\r\n"
  end

  private

  def coda_line(head, fields = {})
    line = head.ljust(128)
    fields.each { |pos, value| line[pos, value.length] = value }
    line
  end

  def coda_date(date) = date.strftime("%d%m%y")

  # Signe (0 crédit, 1 débit) + 15 chiffres à trois décimales.
  def coda_amount(cents) = (cents.negative? ? "1" : "0") + format("%015d", cents.abs * 10)
end
