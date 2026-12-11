#!/usr/bin/env perl
use strict;
use warnings;
use Getopt::Long qw(GetOptions);
use IO::Socket::SSL;
use IPC::Open3 qw(open3);

my $listen_address = '0.0.0.0';
my $listen_port = 443;
my $certificate = '';
my $private_key = '';
my $handler = '';

GetOptions(
    'listen-address=s' => \$listen_address,
    'listen-port=i'    => \$listen_port,
    'certificate=s'    => \$certificate,
    'private-key=s'    => \$private_key,
    'handler=s'        => \$handler,
) or die "引数の指定が不正です。\n";

die "証明書ファイルが指定されていません。\n" unless $certificate ne '' && -f $certificate;
die "秘密鍵ファイルが指定されていません。\n" unless $private_key ne '' && -f $private_key;
die "Web 処理スクリプトが指定されていません。\n" unless $handler ne '' && -x $handler;
die "HTTPS ポート番号が不正です。\n" unless $listen_port >= 1 && $listen_port <= 65535;

my $credential_digest;
if (defined $ENV{EKISPERT_WEB_AUTH_FILE}) {
    require Digest::SHA;
    require MIME::Base64;
    open my $credentials, '<', $ENV{EKISPERT_WEB_AUTH_FILE}
        or die "Web 管理認証ファイルを開けません。\n";
    my @info = stat $credentials;
    die "Web 管理認証ファイルの所有者または権限が不正です。\n"
        unless -f $credentials && $info[4] == 0 && ($info[2] & 0077) == 0;
    my $line = <$credentials> // '';
    chomp $line;
    die "Web 管理認証ファイルの形式が不正です。\n"
        unless $line =~ /\Aadmin:[a-f0-9]{64}\z/ && eof $credentials;
    close $credentials;
    $credential_digest = Digest::SHA::sha256($line);
}

my $server = IO::Socket::SSL->new(
    LocalAddr       => $listen_address,
    LocalPort       => $listen_port,
    Listen          => 16,
    ReuseAddr       => 1,
    SSL_cert_file   => $certificate,
    SSL_key_file    => $private_key,
    SSL_verify_mode => IO::Socket::SSL::SSL_VERIFY_NONE(),
) or die "HTTPS 待受を開始できません: " . IO::Socket::SSL::errstr() . "\n";

sub write_client {
    my ($client, $buffer) = @_;
    my $offset = 0;
    while ($offset < length $buffer) {
        my $written = $client->write(substr($buffer, $offset));
        return 0 unless defined $written && $written > 0;
        $offset += $written;
    }
    return 1;
}

sub write_child {
    my ($child, $buffer) = @_;
    my $offset = 0;
    while ($offset < length $buffer) {
        my $written = syswrite($child, substr($buffer, $offset));
        return 0 unless defined $written && $written > 0;
        $offset += $written;
    }
    return 1;
}

sub send_error {
    my ($client, $status, $message, $response_header) = @_;
    my $body = "$message\n";
    write_client($client, "HTTP/1.1 $status\r\n" . ($response_header // '') . "Content-Type: text/plain; charset=utf-8\r\nContent-Length: " . length($body) . "\r\nConnection: close\r\n\r\n$body");
}

sub authenticated {
    my ($header) = @_;
    return 0 unless defined $header && $header =~ /\ABasic[ \t]+([A-Za-z0-9+\/]{94}==)[ \t]*\z/i;
    my $actual = Digest::SHA::sha256(MIME::Base64::decode_base64($1));
    my $difference = 0;
    $difference |= $_ for unpack('C*', $actual ^ $credential_digest);
    return $difference == 0;
}

sub handle_client {
    my ($client) = @_;
    binmode $client;
    my $request_line = <$client>;
    return unless defined $request_line && $request_line ne '';

    my @headers;
    my @authorization;
    my @upload_headers;
    my $header_size = length($request_line);
    my $content_length = 0;
    while (my $line = <$client>) {
        $header_size += length($line);
        if ($header_size > 65536) {
            send_error($client, '431 Request Header Fields Too Large', '要求ヘッダーが大きすぎます。');
            return;
        }
        if (defined $credential_digest && $line =~ /^Authorization:[ \t]*(.*?)\r?\n$/i) {
            push @authorization, $1;
            next;
        }
        next if defined $credential_digest && $line =~ /^Proxy-Authorization:/i;
        push @headers, $line;
        if ($line =~ /^X-Ekispert-Auto:[ \t]*(.*?)\r?\n$/i) { push @upload_headers, $1; }
        if ($line =~ /^Content-Length:\s*(\d+)\s*$/i) { $content_length = $1; }
        last if $line =~ /^\r?\n$/;
    }
    if (defined $credential_digest) {
        if (@authorization != 1 || !authenticated($authorization[0])) {
            send_error($client, '401 Unauthorized', 'Web 管理の認証が必要です。',
                "WWW-Authenticate: Basic realm=\"Ekispert Linux Management\"\r\nCache-Control: no-store\r\n");
            return;
        }
        if ($request_line =~ /^POST\s/i &&
            (@upload_headers != 1 || $upload_headers[0] !~ /\A[01][ \t]*\z/)) {
            send_error($client, '403 Forbidden', '更新画面からアップロードしてください。');
            return;
        }
    }

    local $ENV{EKISPERT_WEB_LISTEN_PORT} = $listen_port;
    my ($child_input, $child_output);
    my $pid = open3($child_input, $child_output, undef, '/usr/bin/bash', $handler);
    binmode $child_input;
    binmode $child_output;
    if (!write_child($child_input, $request_line) || !write_child($child_input, join('', @headers))) {
        close $child_input;
        close $child_output;
        waitpid($pid, 0);
        send_error($client, '502 Bad Gateway', '更新画面の処理を開始できません。');
        return;
    }

    my $remaining = $content_length;
    while ($remaining > 0) {
        my $chunk = '';
        my $read_size = $client->sysread($chunk, $remaining > 65536 ? 65536 : $remaining);
        if (!defined $read_size || $read_size == 0 || !write_child($child_input, $chunk)) {
            close $child_input;
            close $child_output;
            waitpid($pid, 0);
            return;
        }
        $remaining -= $read_size;
    }
    close $child_input;

    while (1) {
        my $chunk = '';
        my $read_size = sysread($child_output, $chunk, 65536);
        last if !defined $read_size || $read_size == 0;
        last unless write_client($client, $chunk);
    }
    close $child_output;
    waitpid($pid, 0);
}

while (1) {
    my $client = $server->accept();
    if (!$client) {
        warn "HTTPS 接続の受け付けに失敗しました: " . IO::Socket::SSL::errstr() . "\n";
        sleep 1;
        next;
    }
    eval { handle_client($client); };
    warn "HTTPS 要求処理に失敗しました: $@\n" if $@;
    close $client;
}
