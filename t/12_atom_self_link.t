use strict;
use warnings;

use Cwd qw(getcwd);
use File::Temp qw(tempdir);
use Test::More;
use XML::LibXML;
use XML::LibXML::XPathContext;
use YAML qw(DumpFile);

use Perlanet::Simple;

my $original_dir = getcwd();
my $work_dir = tempdir(CLEANUP => 1);
chdir $work_dir or die "Cannot enter $work_dir: $!";
mkdir 'feeds' or die "Cannot create feeds directory: $!";

my $site = 'https://planet.example.org/';
my %config = (
  title       => 'Test Planet',
  description => 'Atom self-link tests',
  author      => { name => 'Test Author', email => 'author@example.org' },
);

my @cases = (
  ['default output', $site, undef, $site . 'atom.xml'],
  ['custom output', $site, 'planet.atom', $site . 'planet.atom'],
  ['nested output', $site, 'feeds/atom.xml', $site . 'feeds/atom.xml'],
  ['site in a subdirectory', $site . 'community/', 'feeds/atom.xml',
    $site . 'community/feeds/atom.xml'],
  ['filename with URL delimiters', $site, 'feed #1%.xml',
    $site . 'feed%20%231%25.xml'],
  ['absolute output', $site, "$work_dir/private.xml", undef],
  ['relative site URL', '/community/', 'relative-site.xml', undef],
);

for my $case (@cases) {
  my ($name, $url, $file, $expected) = @$case;
  subtest $name => sub {
    my $planet = Perlanet->new_with_traits(
      %config,
      traits => ['Perlanet::Trait::FeedFile'],
      config => { url => $url },
      url    => $url,
      (defined $file ? (feed => { file => $file, format => 'Atom' }) : ()),
    );
    $planet->run;
    my $xml = XML::LibXML->load_xml(location => $file // 'atom.xml');
    check_atom($xml, $url, $expected);
  };
}

subtest 'YAML self_link overrides both relative and absolute paths' => sub {
  open my $template, '>', 'index.tt' or die "Cannot write template: $!";
  print {$template} '[% feed.title %]';
  close $template or die "Cannot close template: $!";

  my $public_url = 'https://feeds.example.org/planet.xml';
  for my $file ('override.xml', "$work_dir/override.xml") {
    DumpFile('perlanetrc', {
      %config,
      url       => $site,
      self_link => $public_url,
      feeds     => [],
      feed      => { file => $file, format => 'Atom' },
    });
    Perlanet::Simple->new_with_config(configfile => 'perlanetrc')->run;
    check_atom(XML::LibXML->load_xml(location => $file), $site, $public_url);
  }
};

subtest 'Atom without the FeedFile trait' => sub {
  for my $explicit (undef, 'https://feeds.example.org/planet.xml') {
    my $planet = Perlanet->new(
      %config,
      config => { url => $site },
      url    => $site,
      (defined $explicit ? (self_link => $explicit) : ()),
    );
    my $xml = XML::LibXML->load_xml(string => $planet->build_feed([])->as_xml('Atom'));
    check_atom($xml, $site, $explicit);
  }
};

subtest 'RSS retains its links' => sub {
  Perlanet->new_with_traits(
    %config,
    traits    => ['Perlanet::Trait::FeedFile'],
    config    => { url => $site },
    url       => $site,
    self_link => 'https://feeds.example.org/planet.xml',
    feed      => { file => 'rss.xml', format => 'RSS' },
  )->run;

  my $xml = XML::LibXML->load_xml(location => 'rss.xml');
  my $xpath = XML::LibXML::XPathContext->new($xml);
  $xpath->registerNs(atom => 'http://www.w3.org/2005/Atom');
  is($xpath->findvalue('/rss/channel/link'), $site, 'RSS channel link');
  is($xpath->findvalue('/rss/channel/atom:link[@rel="self"]/@href'),
    $site, 'RSS self link');
};

chdir $original_dir or die "Cannot return to $original_dir: $!";
done_testing;

sub check_atom {
  my ($xml, $url, $expected) = @_;
  my $xpath = XML::LibXML::XPathContext->new($xml);
  $xpath->registerNs(atom => 'http://www.w3.org/2005/Atom');

  my @self_links = $xpath->findnodes('/atom:feed/atom:link[@rel="self"]');
  is_deeply([map { $_->getAttribute('href') } @self_links],
    defined $expected ? [$expected] : [], 'Atom self link');
  is($xpath->findvalue('/atom:feed/atom:id'), $url, 'Atom ID');
  is($xpath->findvalue('/atom:feed/atom:link[@rel="alternate"]/@href'),
    $url, 'HTML alternate link');
}
