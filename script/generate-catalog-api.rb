#!/usr/bin/env ruby
# frozen_string_literal: true

# Generates the catalog data, page stubs and API stubs that Jekyll then builds.
#
# This is the analogue of Homebrew's `brew generate-formula-api`: it is the ONE
# place that knows where your catalog lives. Point it at a different source and
# the rest of the site is unchanged.
#
# Nothing it writes is committed (see .gitignore) -- the source of truth is
# catalog-source/, and everything else is derived on every build.
#
# Usage:
#   script/generate-catalog-api.rb              # real data from catalog-source/
#   script/generate-catalog-api.rb --template   # minimal stubs, no source needed
#
# --template exists so that forks, dependabot PRs and docs-only changes can
# build the site green without access to the real catalog source.

require "fileutils"
require "json"
require "pathname"
require "yaml"

ROOT = Pathname(__dir__).parent.freeze

SOURCE_ITEMS   = (ROOT/"catalog-source/items").freeze
SOURCE_METRICS = (ROOT/"catalog-source/metrics").freeze

DATA_DIR = (ROOT/"_data/catalog").freeze
API_DIR  = (ROOT/"api/catalog").freeze
PAGE_DIR = (ROOT/"catalog").freeze

USE_TEMPLATES = ARGV.include?("--template")

REQUIRED_KEYS = %w[name title summary].freeze

TEMPLATE_ITEMS = [
  {
    "name"    => "example-item",
    "title"   => "Example Item",
    "summary" => "Template placeholder used when building without catalog source.",
    "fields"  => { "status" => "draft" },
    "tags"    => [],
    "links"   => [],
  },
].freeze

class GenerationError < StandardError; end

def config
  @config ||= YAML.load_file(ROOT/"_config.yml", aliases: true).fetch("catalog")
end

def intervals
  @intervals ||= config.dig("metrics", "intervals")&.map { |i| i.fetch("path") } || []
end

def allowed_statuses
  @allowed_statuses ||= (config["statuses"] || {}).keys
end

# Jekyll exposes _data/catalog/<slug>.json as site.data.catalog["<slug>"], so the
# slug has to be a safe filename AND a safe Liquid hash key.
def slugify(name)
  slug = name.to_s.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-+|-+\z/, "")
  raise GenerationError, "cannot derive a slug from name #{name.inspect}" if slug.empty?

  slug
end

def load_items
  return TEMPLATE_ITEMS.dup if USE_TEMPLATES

  unless SOURCE_ITEMS.directory?
    raise GenerationError, "missing catalog source directory: #{SOURCE_ITEMS}"
  end

  files = Pathname.glob(SOURCE_ITEMS/"*.{yml,yaml}").sort
  raise GenerationError, "no catalog items found in #{SOURCE_ITEMS}" if files.empty?

  files.map do |file|
    item = YAML.load_file(file, aliases: true)
    raise GenerationError, "#{file}: expected a YAML mapping" unless item.is_a?(Hash)

    REQUIRED_KEYS.each do |key|
      value = item[key]
      raise GenerationError, "#{file}: missing required key #{key.inspect}" if value.nil? || value.to_s.strip.empty?
    end

    item
  end
end

# Volatile external data. Returned as a hash of interval => { slug => count }.
# A missing interval file is tolerated and reported, NOT fatal: see the
# cache-with-fallback step in .github/workflows/catalog.yml.
def load_metrics
  return {} if USE_TEMPLATES

  intervals.each_with_object({}) do |interval, acc|
    path = SOURCE_METRICS/"#{interval}.json"
    unless path.exist?
      warn "No metrics for interval #{interval} (#{path}); defaulting to zero."
      acc[interval] = {}
      next
    end

    parsed = JSON.parse(path.read)
    raise GenerationError, "#{path}: expected a JSON object" unless parsed.is_a?(Hash)

    acc[interval] = parsed
  end
end

def build_records(items, metrics)
  seen = {}

  items.map do |item|
    slug = slugify(item.fetch("name"))

    if (previous = seen[slug])
      raise GenerationError, "duplicate slug #{slug.inspect} from #{previous.inspect} and #{item['name'].inspect}"
    end
    seen[slug] = item.fetch("name")

    fields = item["fields"] || {}
    raise GenerationError, "#{slug}: `fields` must be a mapping" unless fields.is_a?(Hash)

    status = fields["status"]
    if status && !allowed_statuses.empty? && !allowed_statuses.include?(status.to_s)
      raise GenerationError,
            "#{slug}: status #{status.inspect} is not one of #{allowed_statuses.join(', ')} " \
            "(see `catalog.statuses` in _config.yml)"
    end

    {
      "slug"           => slug,
      "name"           => item.fetch("name"),
      "title"          => item.fetch("title"),
      "summary"        => item.fetch("summary").to_s.strip,
      "fields"         => fields,
      "tags"           => item["tags"] || [],
      "links"          => item["links"] || [],
      "metrics"        => intervals.to_h { |i| [i, metrics.dig(i, slug) || 0] },
      "generated_date" => Time.now.utc.strftime("%F"),
    }
  end
end

def write_data(records)
  FileUtils.rm_rf DATA_DIR
  FileUtils.mkdir_p DATA_DIR

  records.each do |record|
    (DATA_DIR/"#{record.fetch('slug')}.json").write("#{JSON.pretty_generate(record)}\n")
  end
end

# Page and API stubs carry only front matter; the layouts do the rendering.
# This is why 3 layouts can produce an unbounded number of pages.
def write_stubs(records)
  [PAGE_DIR, API_DIR].each do |dir|
    FileUtils.rm_rf dir
    FileUtils.mkdir_p dir
  end

  records.each do |record|
    slug = record.fetch("slug")

    (PAGE_DIR/"#{slug}.html").write(<<~FRONTMATTER)
      ---
      layout: catalog_item
      slug: #{slug}
      title: #{record.fetch('title').to_json}
      permalink: /catalog/#{slug}/
      ---
    FRONTMATTER

    (API_DIR/"#{slug}.json").write(<<~FRONTMATTER)
      ---
      layout: catalog_item_json
      slug: #{slug}
      permalink: /api/catalog/#{slug}.json
      ---
    FRONTMATTER
  end
end

begin
  records = build_records(load_items, load_metrics)
  write_data records
  write_stubs records

  mode = USE_TEMPLATES ? " (template mode)" : ""
  puts "Generated #{records.count} catalog #{records.count == 1 ? 'item' : 'items'}#{mode}."
rescue GenerationError => e
  abort "catalog generation failed: #{e.message}"
rescue JSON::ParserError, Psych::SyntaxError => e
  abort "catalog generation failed: could not parse source: #{e.message}"
end
