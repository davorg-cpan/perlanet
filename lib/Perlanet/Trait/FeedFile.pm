package Perlanet::Trait::FeedFile;

use 5.10.0;
use strict;
use warnings;

use Moose::Role;
use namespace::autoclean;

use File::Spec;
use URI;
use URI::file;

=head1 NAME

Perlanet::Trait::FeedFile - save the aggregated feed to a file

=head1 SYNOPSIS

   my $perlanet = Perlanet->new_with_traits(
     traits => [ 'Perlanet::Trait::FeedFile' ]
   );

   $perlanet->run;

=head1 DESCRIPTION

When the aggregation is complete and the feed is being rendered, it will be
saved to disk in XML format.

For Atom, a relative output filename is resolved against the site's HTTP
or HTTPS URL to derive the feed's C<rel="self"> link. Use a trailing slash
for a site URL that represents a directory. Set C<self_link> to the public
feed URL when using an absolute filename or a different public path. With
an absolute path and no explicit URL, the Atom feed omits the self link.

=head1 ATTRIBUTES

=head2 feed

A hash reference with C<file> for the output path and C<format> for the
serialization format (C<Atom> or C<RSS>). The default is Atom in
C<atom.xml>. An empty C<file> skips this output.

=cut

has 'feed' => (
  isa       => 'HashRef',
  is        => 'ro',
  default   => sub {
    { file => 'atom.xml', format => 'Atom' };
  },
);

around '_atom_self_link' => sub {
  my ($orig, $self) = @_;
  my $explicit = $self->$orig;
  return $explicit if defined $explicit;

  my $file = $self->feed->{file};
  return undef unless defined $file && length $file;
  return undef if File::Spec->file_name_is_absolute($file)
    || $file =~ m{\A(?:\\|[a-z]:[/\\])}i;

  my $site_url = $self->url;
  return undef unless defined $site_url;
  my $base = URI->new($site_url);
  return undef unless ($base->scheme // '') =~ /\Ahttps?\z/i && $base->host;

  return URI->new_abs(URI::file->new($file), $base)->as_string;
};

after 'render' => sub {
  my $self = shift;
  my ($feed) = @_;
  return unless $self->feed->{file};

  open my $feedfile, '>', $self->feed->{file}
    or die 'Cannot open ' . $self->feed->{file} . " for writing: $!\n";
  print $feedfile $feed->as_xml($self->feed->{format});
  close $feedfile;
};

=head1 AUTHOR

Oliver Charles, <oliver.g.charles@googlemail.com>

=head1 COPYRIGHT AND LICENSE

Copyright (c) 2010 by Magnum Solutions Ltd.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself, either Perl version 5.10.0 or,
at your option, any later version of Perl 5 you may have available.

=cut

1;
