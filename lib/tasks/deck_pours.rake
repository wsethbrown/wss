namespace :catalog do
  desc "Preview the reviewed deck recommendations. Set APPLY=yes to link exact matches."
  task link_deck_pours: :environment do
    list = JSON.parse(Rails.root.join("db/catalog/approved_pours.json").read)
    stats = Hash.new(0)
    ApplicationRecord.transaction do
      list.each do |item|
        next if item["review"]

        candidates = PresentationBottle.joins(:presentation).merge(Presentation.published)
          .where(presentations: { title: item.fetch("title") }, bottle_id: nil, flexible: false)
          .where(item.slice("name", "label", "style")).lock.to_a
        next unless candidates.one?

        pour = candidates.first
        if item["flexible"]
          pour.update!(flexible: true)
          stats[:flexible] += 1
          next
        end

        name = item.fetch("catalog")
        exact = Bottle.where("LOWER(name) = LOWER(?)", name).to_a
        # These similarly named releases are different expressions.
        distinct = {
          "Four Roses Small Batch Select" => [ "Four Roses Small Batch Kentucky Bourbon" ],
          "Johnnie Walker Green Label" => [ "Johnnie Walker Black Label" ],
          "George Dickel Signature Recipe" => [ "George Dickel Classic Recipe" ]
        }
        matches = Bottle.match(name).select do |m|
          m.same? || (m.likely? && !distinct.fetch(name, []).include?(m.bottle.name))
        end
        if exact.many? || (exact.empty? && matches.any?) ||
           (exact.one? && item["abv"] && exact.first.abv && exact.first.abv != item["abv"])
          puts "Review manually: #{name}"
          stats[:conflicts] += 1
          next
        end
        bottle = exact.first || Bottle.create!(name: name, style: item["style"], abv: item["abv"])
        stats[:created] += 1 if exact.empty?
        pour.update!(bottle: bottle)
        stats[:linked] += 1
      end
      puts stats.inspect
      unless ENV["APPLY"] == "yes"
        puts "Preview only, rolling back."
        raise ActiveRecord::Rollback
      end
    end
  end
end
