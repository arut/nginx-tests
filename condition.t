#!/usr/bin/perl

# (C) Nginx, Inc.

# Tests for condition module.

###############################################################################

use warnings;
use strict;

use Test::More;

BEGIN { use FindBin; chdir($FindBin::Bin); }

use lib 'lib';
use Test::Nginx;

###############################################################################

select STDERR; $| = 1;
select STDOUT; $| = 1;

my $t = Test::Nginx->new()->has(qw/http condition rewrite/)->plan(38);

$t->write_file_expand('nginx.conf', <<'EOF');

%%TEST_GLOBALS%%

daemon off;

events {
}

http {
    %%TEST_GLOBALS_HTTP%%

    condition $value {
        and;

        $arg_a;
    }

    condition $and {
        and;

        $arg_a;
        $arg_b;
    }

    condition $or {
        or;

        $arg_a;
        $arg_b;
    }

    condition $empty_and {
        and;
    }

    condition $empty_or {
        or;
    }

    condition $equal {
        and;

        $arg_a = 1;
    }

    condition $not_equal {
        and;

        $arg_a != 1;
    }

    condition $complex {
        and;

        $arg_a$arg_b = xy;
    }

    condition $regex {
        and;

        $arg_a ~ ^foo;
    }

    condition $regex_i {
        and;

        $arg_a ~* ^foo;
    }

    condition $regex_not {
        and;

        $arg_a !~ ^foo;
    }

    condition $regex_not_i {
        and;

        $arg_a !~* ^foo;
    }

    condition $capture {
        and;

        $arg_a ~ ^(?P<word>[a-z]+)-([0-9]+)$;
    }

    condition $nested {
        or;

        $and;
        $arg_c;
    }

    condition $included {
        or;

        include condition.conf;
    }

    condition $cached {
        and;

        $uri ~ redirect;
    }

    condition $volatile {
        and;
        volatile;

        $uri ~ redirect;
    }

    server {
        listen       127.0.0.1:8080;
        server_name  localhost;

        location / {
            add_header X-Value     "[$value]";
            add_header X-And       "[$and]";
            add_header X-Or        "[$or]";
            add_header X-Empty     "[$empty_and][$empty_or]";
            add_header X-Equal     "[$equal][$not_equal]";
            add_header X-Complex   "[$complex]";
            add_header X-Regex     "[$regex][$regex_i]";
            add_header X-RegexNot  "[$regex_not][$regex_not_i]";
            add_header X-Capture   "[$capture][$word][$2]";
            add_header X-Nested    "[$nested]";
            add_header X-Included  "[$included]";
            return 204;
        }

        location /cached {
            set $unused "$cached$volatile";
            rewrite ^ /redirect last;
        }
        location /redirect {
            add_header X-Cached   "[$cached]" always;
            add_header X-Volatile "[$volatile]" always;
            return 204;
        }
    }
}

EOF

$t->write_file('condition.conf', '$arg_i = 7;');
$t->run();

###############################################################################

# a single value, nginx logical rules: '' and '0' are false

like(http_get('/'), qr/X-Value: \[\]/, 'value unset');
like(http_get('/?a='), qr/X-Value: \[\]/, 'value empty');
like(http_get('/?a=0'), qr/X-Value: \[\]/, 'value zero');
like(http_get('/?a=1'), qr/X-Value: \[1\]/, 'value one');
like(http_get('/?a=00'), qr/X-Value: \[1\]/, 'value double zero');
like(http_get('/?a=foo'), qr/X-Value: \[1\]/, 'value string');

# the "and" logical operation

like(http_get('/'), qr/X-And: \[\]/, 'and none');
like(http_get('/?a=1'), qr/X-And: \[\]/, 'and first');
like(http_get('/?b=1'), qr/X-And: \[\]/, 'and second');
like(http_get('/?a=1&b=1'), qr/X-And: \[1\]/, 'and both');
like(http_get('/?a=1&b=0'), qr/X-And: \[\]/, 'and second false');

# the "or" logical operation

like(http_get('/'), qr/X-Or: \[\]/, 'or none');
like(http_get('/?a=1'), qr/X-Or: \[1\]/, 'or first');
like(http_get('/?b=1'), qr/X-Or: \[1\]/, 'or second');
like(http_get('/?a=1&b=1'), qr/X-Or: \[1\]/, 'or both');
like(http_get('/?a=0&b=0'), qr/X-Or: \[\]/, 'or both false');

# blocks without conditions

like(http_get('/'), qr/X-Empty: \[1\]\[\]/, 'empty block');

# the "=" and "!=" operations

like(http_get('/?a=1'), qr/X-Equal: \[1\]\[\]/, 'equal match');
like(http_get('/?a=2'), qr/X-Equal: \[\]\[1\]/, 'equal no match');
like(http_get('/'), qr/X-Equal: \[\]\[1\]/, 'equal unset');
like(http_get('/?a=0'), qr/X-Equal: \[\]\[1\]/, 'equal false value');

# complex values on both sides

like(http_get('/?a=x&b=y'), qr/X-Complex: \[1\]/, 'complex match');
like(http_get('/?a=x&b=z'), qr/X-Complex: \[\]/, 'complex no match');

# the "~", "~*", "!~" and "!~*" operations

like(http_get('/?a=foobar'), qr/X-Regex: \[1\]\[1\]/, 'regex match');
like(http_get('/?a=FOOBAR'), qr/X-Regex: \[\]\[1\]/, 'regex caseless');
like(http_get('/?a=barfoo'), qr/X-Regex: \[\]\[\]/, 'regex no match');
like(http_get('/?a=foobar'), qr/X-RegexNot: \[\]\[\]/, 'regex negative');
like(http_get('/?a=FOOBAR'), qr/X-RegexNot: \[1\]\[\]/,
	'regex negative caseless');
like(http_get('/?a=barfoo'), qr/X-RegexNot: \[1\]\[1\]/,
	'regex negative no match');

# regex captures are available outside of the condition

like(http_get('/?a=foo-42'), qr/X-Capture: \[1\]\[foo\]\[42\]/, 'captures');
like(http_get('/?a=42-foo'), qr/X-Capture: \[\]\[\]\[\]/, 'captures no match');

# a condition variable used in another condition

like(http_get('/?a=1&b=1'), qr/X-Nested: \[1\]/, 'nested condition');
like(http_get('/?c=1'), qr/X-Nested: \[1\]/, 'nested other');
like(http_get('/?a=1'), qr/X-Nested: \[\]/, 'nested false');

# the "include" parameter

like(http_get('/?i=7'), qr/X-Included: \[1\]/, 'include');
like(http_get('/?i=8'), qr/X-Included: \[\]/, 'include no match');

# the "volatile" parameter, the value is not cached between evaluations;
# both conditions are evaluated in /cached, where $uri does not match,
# and then re-used in /redirect, where $uri does match

like(http_get('/cached'), qr/X-Cached: \[\]/, 'cached');
like(http_get('/cached'), qr/X-Volatile: \[1\]/, 'volatile');

###############################################################################
