# Perlanet developer guide

Perlanet is a Perl 5.34+ command-line tool and library for aggregating Atom and RSS feeds. It runs one aggregation and hands the result to a renderer. The standard CLI writes a Template Toolkit page and a combined XML feed, and can also write an OPML subscription list.

## Set up and test a checkout

Use the dependency declarations in [Build.PL](Build.PL). With `cpanm` and a build toolchain available, run these commands from the repository root. The [CI workflow](.github/workflows/perltest.yml) installs `libxml2` and `libxml2-dev` on Ubuntu and installs `Alien::TidyHTML5` before the remaining dependencies.

```sh
cpanm --notest Module::Build Alien::TidyHTML5
cpanm --notest --installdeps .
prove -l t
```

`prove -l` loads the checkout's `lib/`. Install `CHI` to exercise caching, `XML::OPML::SimpleGen` to exercise OPML, and `Test::Pod` and `Test::Pod::Coverage` to enable the corresponding POD checks. Run the tests serially because several tests write and remove the same output files under `t/`.

The [live fetch test](t/07_page.t) contacts `https://blog.dave.org.uk/feed` using the base class. The rest of the suite can run offline. Feed fixtures are in [t/data/](t/data/) and the fixture configurations use URLs such as `file:data/davblog.xml`.

```sh
prove -l t/{01*,02*,03*,04*,05*,06*,08*,09*,10*,11*,12*,pod*}.t
```

To exercise the actual CLI offline, copy the fixture configuration, feed data and template to a temporary working directory. This leaves the generated files available for inspection and avoids overwriting the tracked `t/atom.xml`.

```sh
repo=$(pwd)
work=$(mktemp -d)
cp -R t/testrc t/index.tt t/data "$work/"
(
  cd "$work" || exit
  perl -I"$repo/lib" "$repo/bin/perlanet" testrc &&
    ls -l index.html rss.xml opml.xml
)
```

This smoke test requires `XML::OPML::SimpleGen`. The fixture writes Atom XML to `rss.xml` because `feed.format` controls the format independently of the filename.

## Follow one run

[bin/perlanet](bin/perlanet) takes an optional configuration path, defaults to `./perlanetrc`, and calls `Perlanet::Simple->new_with_config(...)->run`. Relative paths in typical configurations, including the template and generated files, resolve from the working directory. Passing a path to a configuration in another directory does not change the working directory.

| Phase | What happens |
| --- | --- |
| Load configuration | [YAMLConfig](lib/Perlanet/Trait/YAMLConfig.pm) reads UTF-8 YAML. [Role::Config](lib/Perlanet/Role/Config.pm) constructs a `Perlanet::Feed` for each source and creates a CHI file cache with a 30-day expiry when `cache_dir` and CHI are available. |
| Fetch and parse | [`fetch_feeds`](lib/Perlanet.pm) calls `fetch_feed` for each source with a feed URL and parses the response with `XML::Feed`. It mutates successful source objects by attaching the parsed feed and filling in an empty title. It returns an arrayref of successful sources. Per-source fetch and parse exceptions warn and allow the next source to proceed. |
| Select entries | `select_feed_entries` works on raw `XML::Feed::Entry` objects. It filters spam, fixes up date fields, sorts, applies the cutoff, and then truncates to the per-source limit. `select_entries` wraps the selected entries in `Perlanet::Entry` objects with references to their sources. |
| Merge and clean | `run` sorts the combined arrayref of wrappers. `clean_entries` cleans nonempty content and summary bodies in place through `clean_html`. |
| Build and render | `build_feed` constructs a new `Perlanet::Feed` for the aggregate. `render($feed)` hands it to the configured output hooks. `Perlanet::Feed->as_xml($format)` builds an `XML::Feed` for serialization and adds the underlying entries. |

[Perlanet::Feed](lib/Perlanet/Feed.pm) models both a configured source and the aggregate. A fetched source exposes its parsed entries through `_xml_feed->entries`. The aggregate's `entries` accessor returns an arrayref of [Perlanet::Entry](lib/Perlanet/Entry.pm) wrappers. Each wrapper delegates fields such as `title`, `issued`, and `content` to the underlying XML entry and exposes the source through `entry->feed`.

## Configuration and selection details

- The top-level `url` identifies the planet. Each source has a separate `feed` URL. The old source key `url` is accepted with a warning when it supplies the URL, and the old `Perlanet::Feed->url` accessor warns and forwards to `feed`. Source `title` is a required constructor field. An empty string lets the fetch phase fill it from the parsed feed.
- `entries_per_feed` defaults to **5**. A defined source `max_entries` overrides it, including **0** for unlimited selection from that source. A global `entries_per_feed` of **0** allows all sources without their own limits to contribute every qualifying entry. `entries` has a default of 10, but the current pipeline does not enforce a limit on the combined result. The loader's top-level `max_entries` compatibility mapping also has no effect on the count.
- Sorting runs newest first and uses `modified` by default. `entry_sort_order: issued` uses the publication date. Each ordering falls back to the other date when its preferred field is absent. The cutoff always uses `issued` first and keeps entries strictly newer than the cutoff. An entry missing both dates is assigned the Unix epoch. The default cutoff is computed lazily as the current time minus 1,000 years. [Perlanet::Types](lib/Perlanet/Types.pm) provides the Moose coercions for date and duration inputs.
- `spam_filter` is a list of Perl regex fragments joined as alternatives. The filter checks the title and the content body, falling back to the summary body if content is undefined. This runs before HTML cleanup and before the per-source cap.
- The `config` hash is the normalized configuration. It includes source objects in `feeds`, arbitrary extra YAML keys for templates, and a self-reference under `config`. The loader consumes `cache_dir` when it builds the cache object. Code constructing the aggregator directly for a full run should supply a `config` hash and an arrayref of `Perlanet::Feed` objects.

## Choose an extension point

The base [Perlanet](lib/Perlanet.pm) class supplies the pipeline, a no-op `render`, and a pass-through `clean_html`. Use a subclass or compose roles with MooseX::Traits for a custom runner. [Perlanet::Simple](lib/Perlanet/Simple.pm) is the reference composition for the CLI.

| Change | Where to start |
| --- | --- |
| Configuration source | Implement `read_config` in a role that consumes `Perlanet::Role::Config`. Use `get_config` for the same normalization as the YAML loader. |
| Requests or caching | Check both the base `fetch_feed` and the [Cache role](lib/Perlanet/Trait/Cache.pm). The role replaces the base fetch implementation even when no cache is configured, so the CLI relies on `fetch_feeds` for per-source error handling. The lazy user agent uses environment proxies and a 20-second timeout. `Simple` applies the configured `agent` string. |
| HTML cleanup | [Scrubber](lib/Perlanet/Trait/Scrubber.pm) applies the markup rules, then [Tidy](lib/Perlanet/Trait/Tidy.pm) normalizes the markup with HTML::T5. `Simple` removes a particular empty Blogspot `div` after both roles finish. `PERLANET_DEBUG=1` emits warnings as the cleanup wrappers are entered, before their transformations run. |
| Page or aggregate XML | [TemplateToolkit](lib/Perlanet/Trait/TemplateToolkit.pm) and [FeedFile](lib/Perlanet/Trait/FeedFile.pm) are `after render` hooks. Templates get the aggregate as `feed`, the normalized hash as `config`, and the aggregator object as deprecated `cfg`. `feed.file` can be set to an empty string to skip writing XML. Render errors propagate and file outputs are written independently. |
| Atom self URL | The base class reads an explicit `self_link` through `_atom_self_link`. The FeedFile role wraps that method to infer the public URL for relative filenames. The aggregate carries the legacy RSS self URL separately so `as_xml` can use the link for the requested format. |
| Subscription list | [OPML](lib/Perlanet/Trait/OPML.pm) wraps `fetch_feeds`, so it writes the list before selection and rendering. It uses successful sources, including those that later contribute no entries. The current implementation writes the source `feed` URL into both `xmlUrl` and `htmlUrl`. |

## Find the relevant tests

| Area | Tests |
| --- | --- |
| Full output and pipeline phases | [01_basic.t](t/01_basic.t), [02_phases.t](t/02_phases.t), [04_mps.t](t/04_mps.t) |
| Missing config and old source URL compatibility | [03_noconf.t](t/03_noconf.t), [10_rename_url.t](t/10_rename_url.t) |
| Fetching, caching and OPML | [05_cache.t](t/05_cache.t), [07_page.t](t/07_page.t), [08_opml.t](t/08_opml.t) |
| Date ordering, per-source limits and spam filtering | [06_youtube.t](t/06_youtube.t), [09_entries.t](t/09_entries.t), [11_spam.t](t/11_spam.t) |
| Atom self URL and RSS link compatibility | [12_atom_self_link.t](t/12_atom_self_link.t) |
| POD syntax and coverage of public methods | [pod.t](t/pod.t), [pod_coverage.t](t/pod_coverage.t) |

## Packaging

[Build.PL](Build.PL) is the source of CPAN dependency metadata. `perl Build.PL` creates `Build`, and `./Build dist` assembles the release from [MANIFEST](MANIFEST). Update [Changes](Changes) and the version in [lib/Perlanet.pm](lib/Perlanet.pm) when preparing a release.

The [Dockerfile](docker/Dockerfile) installs a pinned CPAN release. A plain `docker build docker` builds that release, so use the checkout's CLI smoke test to verify local changes. [docker/build](docker/build) builds and pushes image tags and is used by the [publishing workflow](.github/workflows/publish_image.yml).
