# frozen_string_literal: true

source "https://rubygems.org"

# Deliberately NOT pinned to .ruby-version. Upstream pins an exact portable-ruby
# that only Homebrew's CI provides; that pin is a large part of why the fork
# could not be built locally. Any modern Ruby works here.
ruby ">= 3.1"

gem "jekyll", "~> 4.4"
gem "jekyll-redirect-from", "~> 0.17"
gem "jekyll-seo-tag", "~> 2.9"
gem "jekyll-sitemap", "~> 1.4"

group :test do
  gem "html-proofer", "~> 5.0"
end
