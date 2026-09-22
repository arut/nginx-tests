#!/usr/bin/perl

# (C) Nginx, Inc.

# Tests for stream condition module.

###############################################################################

use warnings;
use strict;

use Test::More;

BEGIN { use FindBin; chdir($FindBin::Bin); }

use lib 'lib';
use Test::Nginx;
use Test::Nginx::Stream qw/ stream /;

###############################################################################

select STDERR; $| = 1;
select STDOUT; $| = 1;

my $t = Test::Nginx->new()
	->has(qw/stream stream_condition stream_return stream_map/);

$t->write_file_expand('nginx.conf', <<'EOF');

%%TEST_GLOBALS%%

daemon off;

events {
}

stream {
    %%TEST_GLOBALS_STREAM%%

    map $server_port $a {
        %%PORT_8081%%  1;
        %%PORT_8082%%  0;
        %%PORT_8083%%  foo;
        default        '';
    }

    map $server_port $b {
        %%PORT_8081%%  1;
        %%PORT_8082%%  1;
        default        '';
    }

    condition $value {
        and;

        $a;
    }

    condition $and {
        and;

        $a;
        $b;
    }

    condition $or {
        or;

        $a;
        $b;
    }

    condition $empty_and {
        and;
    }

    condition $empty_or {
        or;
    }

    condition $equal {
        and;

        $a = 1;
    }

    condition $not_equal {
        and;

        $a != 1;
    }

    condition $regex {
        and;

        $a ~ ^FOO;
    }

    condition $regex_i {
        and;

        $a ~* ^FOO;
    }

    condition $regex_not {
        and;

        $a !~ ^FOO;
    }

    condition $capture {
        and;

        $server_port ~ ^(?P<port>[0-9]+)$;
    }

    condition $nested {
        or;

        $and;
        $equal;
    }

    condition $included {
        or;

        include condition.conf;
    }

    server {
        listen  127.0.0.1:8081;
        listen  127.0.0.1:8082;
        listen  127.0.0.1:8083;
        listen  127.0.0.1:8084;
        return  "v[$value] and[$and] or[$or] ea[$empty_and] eo[$empty_or] eq[$equal] ne[$not_equal] re[$regex] rei[$regex_i] ren[$regex_not] c[$capture:$port] n[$nested] i[$included]";
    }
}

EOF

$t->write_file('condition.conf', '$b = 1;');
$t->run()->plan(12);

###############################################################################

# port 8081: a=1 b=1, port 8082: a=0 b=1
# port 8083: a=foo b='', port 8084: a='' b=''

my %r;
$r{$_} = stream('127.0.0.1:' . port($_))->read() for 8081 .. 8084;

# a single value, nginx logical rules: '' and '0' are false

like($r{8081}, qr/v\[1\]/, 'value one');
like($r{8082}, qr/v\[\]/, 'value zero');
like($r{8083}, qr/v\[1\]/, 'value string');
like($r{8084}, qr/v\[\]/, 'value empty');

# the "and" and "or" logical operations

like($r{8081}, qr/and\[1\] or\[1\]/, 'and or true');
like($r{8082}, qr/and\[\] or\[1\]/, 'and false or true');
like($r{8084}, qr/and\[\] or\[\]/, 'and or false');

# blocks without conditions

like($r{8081}, qr/ea\[1\] eo\[\]/, 'empty block');

# the "=" and "!=" operations

like($r{8081}, qr/eq\[1\] ne\[\]/, 'equal');
like($r{8082}, qr/eq\[\] ne\[1\]/, 'not equal');

# the "~", "~*" and "!~" operations

like($r{8083}, qr/re\[\] rei\[1\] ren\[1\]/, 'regex caseless');

# regex captures are available outside of the condition

like($r{8081}, qr/c\[1:\Q@{[port(8081)]}\E\]/, 'captures');

###############################################################################
