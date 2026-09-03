#!/usr/bin/env perl
# 去 AI 味表面层扫描引擎（第 3 层可机械计数项）
#
# 用法: perl deslop-scan.pl <正文文件> <报告文件>
#       一般由 deslop-scan.sh 调用；词表与阈值见同目录 deslop-lexicon.txt。
# 退出码: 0 = 无超标项；1 = 存在超标项；2 = 用法或环境错误。
#
# 本脚本只输出密度数据与原文证据，不输出 AI 概率，不做作者身份判定。
# 第 1 层（叙事架构）与第 2 层（话语流）不可机械计数，由人按 references/anti-ai-*.md 判断。

use strict;
use warnings;
use utf8;
use File::Basename qw(basename dirname);
use File::Path qw(make_path);
use Encode qw(decode_utf8);

binmode(STDOUT, ':encoding(UTF-8)');
binmode(STDERR, ':encoding(UTF-8)');

# 分布类阈值（词表管词频，这里管形状；两处都是通用基线，题材预算优先）
my $PARA_CV_MIN   = 0.35;   # 段长变异系数低于此值 = 段长均匀
my $SENT_CV_MIN   = 0.40;   # 句长变异系数低于此值 = 句长方差过小
my $LONG_PARA     = 200;    # 单段中文字数超过此值 = 超长段
my $SHORT_SENT    = 8;      # 短句上界（含）
my $LONG_SENT     = 30;     # 长句下界（含）
my $SHORT_RATIO   = 0.80;   # 短句占比超过此值 = 过度矫正提示
my $ENUM_THREE    = 0.60;   # 三项列举占比超过此值且不少于 3 次 = 三连排比提示
my $TAG_FANCY_MIN = 3;      # 修饰性标签达到此数且多于朴素标签 = 腔调轮换
my $MIN_CHARS     = 500;    # 低于此字数时密度类指标不稳定，只记提示

my ($target, $report_path) = @ARGV;
if (!defined $target || !defined $report_path) {
    print STDERR "[错误] 用法: perl deslop-scan.pl <正文文件> <报告文件>\n";
    exit 2;
}

my $lex_path = dirname($0) . '/deslop-lexicon.txt';
my @groups;
{
    open(my $lex_fh, '<:encoding(UTF-8)', $lex_path)
        or die_usage("无法读取词表: " . decode_utf8($lex_path));
    while (my $line = <$lex_fh>) {
        chomp $line;
        $line =~ s/\r+$//;          # 词表可能以 CRLF 检出，残留的 \r 会毁掉每组最后一个词
        next if $line =~ /^\s*(?:#|$)/;
        my @f = split /\t/, $line, -1;
        die_usage("词表第 $. 行应有 7 个制表符字段，实际 " . scalar(@f)) if @f != 7;
        push @groups, {
            id => $f[0], label => $f[1], severity => $f[2],
            mode => $f[3], limit => $f[4] + 0, scope => $f[5], terms => $f[6],
        };
    }
    close $lex_fh;
    die_usage("词表没有可用条目: " . decode_utf8($lex_path)) unless @groups;
}

open(my $fh, '<:encoding(UTF-8)', $target)
    or die_usage("无法读取正文: " . decode_utf8($target));
my $raw = do { local $/; <$fh> };
close $fh;
$raw = '' unless defined $raw;

my $body = $raw;
$body =~ s/\r//g;
$body =~ s/\A\s*---\s*\n.*?\n---\s*\n//s;    # frontmatter
$body =~ s/<!--.*?-->//gs;                    # HTML 注释
$body =~ s/^\s{0,3}#{1,6}\s+.*$//mg;          # 标题
$body =~ s/^\s*>.*$//mg;                      # 引用块：读取回执等元信息，不是正文

my @paras;
for my $line (split /\n/, $body) {
    $line =~ s/^\s+//;
    $line =~ s/\s+$//;
    push @paras, $line if $line =~ /\S/;
}

my $chapter_text = join "\n", @paras;
my $cjk = cjk_count($chapter_text);
my $title = ($raw =~ /^\s{0,3}#\s+(.+?)\s*$/m) ? $1 : decode_utf8(basename($target));

my %scope_text = (
    chapter => $chapter_text,
    head    => (@paras ? $paras[0] : ''),
    tail    => (@paras >= 2 ? join("\n", @paras[-2 .. -1]) : (@paras ? $paras[-1] : '')),
);

# ---------- 词频扫描 ----------
my (@hard, @hint, %tag_groups, %group_total);

for my $g (@groups) {
    if ($g->{mode} =~ /^tag_/) {
        $tag_groups{ $g->{mode} } = $g;
        next;
    }
    my $text = exists $scope_text{ $g->{scope} } ? $scope_text{ $g->{scope} } : '';
    my $re = compile_terms($g);
    my $hit = scan_text($text, $re);
    $group_total{ $g->{id} } = $hit->{total};
    my $bucket = $g->{severity} eq 'hint' ? \@hint : \@hard;

    if ($g->{mode} eq 'each') {
        for my $term (sort { $hit->{tally}{$b} <=> $hit->{tally}{$a} || $a cmp $b } keys %{ $hit->{tally} }) {
            my $n = $hit->{tally}{$term};
            next if $n <= $g->{limit};
            push @$bucket, {
                label => $g->{label}, hit => $term,
                value => "$n 次", base => scope_label($g->{scope}) . " ≤$g->{limit}",
                evidence => $hit->{ev}{$term} || [],
            };
        }
    }
    elsif ($g->{mode} eq 'total') {
        if ($hit->{total} > $g->{limit}) {
            push @$bucket, {
                label => $g->{label}, hit => top_terms($hit->{tally}),
                value => "$hit->{total} 次",
                base  => ($g->{limit} == 0 ? '出现即记' : scope_label($g->{scope}) . " ≤$g->{limit}"),
                evidence => $hit->{first_ev},
            };
        }
    }
    elsif ($g->{mode} eq 'density') {
        my $rate = $cjk > 0 ? $hit->{total} * 1000 / $cjk : 0;
        if ($rate > $g->{limit}) {
            push @$bucket, {
                label => $g->{label}, hit => top_terms($hit->{tally}),
                value => sprintf('%.1f 次/千字（%d 次）', $rate, $hit->{total}),
                base  => "每千字 ≤$g->{limit}",
                evidence => $hit->{first_ev},
            };
        }
    }
    else {
        die_usage("词表 $g->{id} 的 mode 不支持: $g->{mode}");
    }
}

# ---------- 对话标签：修饰性 vs 朴素 ----------
my ($fancy_n, $plain_n, @tag_ev) = (0, 0);
if (exists $tag_groups{tag_fancy} && exists $tag_groups{tag_plain}) {
    my $fancy_re = compile_terms($tag_groups{tag_fancy});
    my $plain_re = compile_terms($tag_groups{tag_plain});
    my $fancy_hit = scan_text($chapter_text, $fancy_re);
    $fancy_n = $fancy_hit->{total};
    @tag_ev  = @{ $fancy_hit->{first_ev} };
    my $masked = $chapter_text;
    $masked =~ s/$fancy_re/\x{3000}/g;          # 先遮住修饰标签，避免重复计数
    $plain_n = scan_text($masked, $plain_re)->{total};
    if ($fancy_n >= $TAG_FANCY_MIN && $fancy_n > $plain_n) {
        push @hard, {
            label => '腔调轮换（对话标签）', hit => top_terms($fancy_hit->{tally}),
            value => "修饰性 $fancy_n 处 / 朴素 $plain_n 处",
            base  => "修饰性 <$TAG_FANCY_MIN 处，或不多于朴素标签",
            evidence => \@tag_ev,
        };
    }
}

# ---------- 分布统计 ----------
my @para_lens = map { cjk_count($_) } @paras;
my ($p_mean, $p_cv, $p_min, $p_max, $p_med) = stats(@para_lens);
my $single_paras = 0;
for my $p (@paras) {
    my $stops = 0;
    $stops++ while $p =~ /[。！？…]/g;
    $single_paras++ if $stops <= 1;
}
my @long_paras;
for my $i (0 .. $#paras) {
    push @long_paras, $i + 1 if $para_lens[$i] > $LONG_PARA;
}

my @sent_lens = grep { $_ > 0 } map { cjk_count($_) } split /(?:[。！？…]+|\n)/, $chapter_text;
my ($s_mean, $s_cv, $s_min, $s_max, $s_med) = stats(@sent_lens);
my $short_n = grep { $_ <= $SHORT_SENT } @sent_lens;
my $long_n  = grep { $_ >= $LONG_SENT } @sent_lens;
my $short_ratio = @sent_lens ? $short_n / scalar(@sent_lens) : 0;

my %enum;
{
    my $item = '[^\s、，。！？；：“”‘’「」\n]{1,6}';
    while ($chapter_text =~ /((?:$item、)+$item)/g) {
        my $n = 1 + ($1 =~ tr/、//);
        $enum{ $n >= 4 ? '4+' : $n }++;
    }
}
my $enum_total = 0;
$enum_total += $_ for values %enum;
my $enum_three = $enum{3} || 0;

# 禁用词密度分档（anti-ai-writing.md「诊断与分级」的量化指标之一）
my $banned_total = 0;
for my $g (@groups) {
    next unless $g->{id} =~ /^(?:banned_|quota_|sensitive_)/;
    $banned_total += $group_total{ $g->{id} } || 0;
}
my $banned_rate = $cjk > 0 ? $banned_total * 1000 / $cjk : 0;
my $banned_grade = $banned_rate <= 5 ? '轻度' : ($banned_rate <= 15 ? '中度' : '重度');

# ---------- 形状类判定 ----------
if (@paras >= 5 && $p_cv < $PARA_CV_MIN) {
    push @hint, mk_shape('段长均匀（节拍器化）', sprintf('变异系数 %.2f', $p_cv),
        sprintf('≥%.2f', $PARA_CV_MIN), '段长要参差，允许单句成段');
}
if (@long_paras) {
    push @hint, mk_shape('超长段', join('、', map { "第 $_ 段" } @long_paras[0 .. ($#long_paras > 2 ? 2 : $#long_paras)]),
        "单段 ≤$LONG_PARA 字", '手机端阅读优先拆段');
}
if (@paras >= 8 && $single_paras == 0) {
    push @hint, mk_shape('无单句成段', '0 段', '≥1 段', '单句成段是人味节奏的常用手段');
}
if (@sent_lens >= 10 && $s_cv < $SENT_CV_MIN) {
    push @hint, mk_shape('句长方差过小', sprintf('变异系数 %.2f', $s_cv),
        sprintf('≥%.2f', $SENT_CV_MIN), '整章句长方差过小同样是指纹');
}
if (@sent_lens >= 10 && $short_ratio > $SHORT_RATIO) {
    push @hint, mk_shape('过度矫正：全篇短句', sprintf('短句占比 %.0f%%', $short_ratio * 100),
        sprintf('≤%.0f%%', $SHORT_RATIO * 100), '按免检清单单列为提示，不再压句长');
}
if ($cjk >= $MIN_CHARS && ($group_total{simile} || 0) == 0) {
    push @hint, mk_shape('过度矫正：零比喻', '0 处', '≥1 处', '全章零比喻属于反方向极端，不必再删');
}
if ($enum_three >= 3 && $enum_total > 0 && $enum_three / $enum_total > $ENUM_THREE) {
    push @hint, mk_shape('三连排比癖', sprintf('三项列举 %d 次（占 %.0f%%）', $enum_three, $enum_three * 100 / $enum_total),
        sprintf('≤%.0f%%', $ENUM_THREE * 100), '列举换成二项或四项');
}
if ($cjk < $MIN_CHARS) {
    push @hint, mk_shape('篇幅不足无法判定', "$cjk 字", "≥$MIN_CHARS 字", '密度类指标在短文本上不稳定');
}

# ---------- 报告 ----------
my $report_dir = dirname($report_path);
make_path($report_dir) if $report_dir ne '' && !-d $report_dir;

my @out;
push @out, "# 去 AI 味表面层扫描 —— $title";
push @out, '';
push @out, '> 范围：第 3 层（表面文字）中可机械计数的项。第 1 层（叙事架构）与第 2 层（话语流）由人按 `references/anti-ai-architecture.md`、`references/anti-ai-discourse.md` 判断，脚本不判。';
push @out, '> 本报告只给密度数据与原文证据，**不输出 AI 概率，不做作者身份判定**。';
push @out, '> 阈值是未配置题材预算时的通用基线；`memory/project_style.md` 有预算时以预算为准。判定原则见 `references/anti-ai-overview.md` 第 5-7 节：单次命中不算证据，成簇才算。';
push @out, '';
push @out, '| 项 | 值 |';
push @out, '|---|---|';
push @out, '| 扫描文件 | `' . decode_utf8($target) . '` |';
push @out, "| 中文字数 | $cjk |";
push @out, '| 段落数 | ' . scalar(@paras) . ' |';
push @out, '| 句子数 | ' . scalar(@sent_lens) . ' |';
push @out, '| 超标项 | ' . scalar(@hard) . ' |';
push @out, '| 提示项 | ' . scalar(@hint) . ' |';
push @out, '';
push @out, '## 超标项';
push @out, '';
push @out, findings_table(\@hard, '无超标项。');
push @out, '## 提示项（记录，不一定改）';
push @out, '';
push @out, findings_table(\@hint, '无提示项。');
push @out, '## 分布数据';
push @out, '';
push @out, '### 禁用词密度分档';
push @out, '';
push @out, '| 指标 | 值 |';
push @out, '|---|---|';
push @out, "| 命中合计 | $banned_total 次 |";
push @out, sprintf('| 每千字 | %.1f |', $banned_rate);
push @out, "| 第 3 层分档 | $banned_grade（轻度 ≤5 / 中度 6-15 / 重度 >15） |";
push @out, '';
push @out, '> 分档只决定第 3 层过几个 Gate、跑几遍（见 `anti-ai-writing.md`「诊断与分级」）；要不要动第 1、2 层按 `anti-ai-overview.md` 第 6 节判断。';
push @out, '';
push @out, '### 段长';
push @out, '';
push @out, '| 指标 | 值 |';
push @out, '|---|---|';
push @out, sprintf('| 平均字数 | %.1f |', $p_mean);
push @out, "| 中位数 | $p_med |";
push @out, "| 最短 / 最长 | $p_min / $p_max |";
push @out, sprintf('| 变异系数 | %.2f |', $p_cv);
push @out, "| 单句成段 | $single_paras 段 |";
push @out, '| 超长段 | ' . scalar(@long_paras) . " 段（>$LONG_PARA 字） |";
push @out, '';
push @out, '### 句长';
push @out, '';
push @out, '| 指标 | 值 |';
push @out, '|---|---|';
push @out, sprintf('| 平均字数 | %.1f |', $s_mean);
push @out, "| 中位数 | $s_med |";
push @out, "| 最短 / 最长 | $s_min / $s_max |";
push @out, sprintf('| 变异系数 | %.2f |', $s_cv);
push @out, sprintf('| 短句（≤%d 字） | %d 句（%.0f%%） |', $SHORT_SENT, $short_n, $short_ratio * 100);
push @out, sprintf('| 长句（≥%d 字） | %d 句 |', $LONG_SENT, $long_n);
push @out, '';
push @out, '### 列举与对话标签';
push @out, '';
push @out, '| 指标 | 值 |';
push @out, '|---|---|';
push @out, '| 二项列举 | ' . ($enum{2} || 0) . ' 次 |';
push @out, "| 三项列举 | $enum_three 次 |";
push @out, '| 四项及以上 | ' . ($enum{'4+'} || 0) . ' 次 |';
push @out, "| 修饰性对话标签 | $fancy_n 处 |";
push @out, "| 朴素对话标签 | $plain_n 处 |";
push @out, '';
push @out, '## 脚本不判的部分';
push @out, '';
push @out, '- 第 1 层：主题被旁白讲白、单线因果无缺口、结局三件套、配角全员围绕主角、爽点零阻力 → `references/anti-ai-architecture.md`';
push @out, '- 第 2 层：段首列成摘要、中段塌陷、转场同一公式、章末钩子类型重复、开场三件套 → `references/anti-ai-discourse.md`';
push @out, '- 成簇判定、免检清单、强度分级与规则优先级 → `references/anti-ai-overview.md` 第 5-8 节';
push @out, '- 带证据的完整诊断报告格式 → `references/anti-ai-rubric.md`';
push @out, '';

open(my $out_fh, '>:encoding(UTF-8)', $report_path)
    or die_usage("无法写入报告: " . decode_utf8($report_path));
print $out_fh "$_\n" for @out;
close $out_fh;

print "========================================\n";
print "  去 AI 味表面层扫描 (deslop scan)\n";
print "========================================\n";
print '扫描文件: ' . decode_utf8($target) . "\n";
print "中文字数: $cjk\n";
print '段落数: ' . scalar(@paras) . "  句子数: " . scalar(@sent_lens) . "\n";
print sprintf("禁用词密度: %.1f 次/千字（%d 次，第 3 层分档 %s）\n", $banned_rate, $banned_total, $banned_grade);
print '超标项: ' . scalar(@hard) . "\n";
for my $f (@hard) {
    print "  [超标] $f->{label}";
    print " / $f->{hit}" if defined $f->{hit} && $f->{hit} ne '';
    print " → $f->{value}（基线 $f->{base}）\n";
}
print '提示项: ' . scalar(@hint) . "\n";
for my $f (@hint) {
    print "  [提示] $f->{label} → $f->{value}\n";
}
print '报告: ' . decode_utf8($report_path) . "\n";
exit(@hard ? 1 : 0);

# ---------- 工具函数 ----------

sub die_usage {
    my ($message) = @_;
    print STDERR "[错误] $message\n";
    exit 2;
}

sub compile_terms {
    my ($g) = @_;
    my $re = eval { qr/$g->{terms}/ };
    die_usage("词表 $g->{id} 的正则无法编译") unless $re;
    return $re;
}

# 返回 { total, tally => {命中串 => 次数}, ev => {命中串 => [证据]}, first_ev => [证据] }
sub scan_text {
    my ($text, $re) = @_;
    my %tally;
    my %ev;
    my @first_ev;
    my $total = 0;
    while ($text =~ /$re/g) {
        my ($s, $e) = ($-[0], $+[0]);
        last if $e == $s;                       # 防御零宽匹配
        my $m = substr($text, $s, $e - $s);
        $tally{$m}++;
        $total++;
        my $item = { term => $m, snip => excerpt($text, $s, $e) };
        push @{ $ev{$m} }, $item if !$ev{$m} || @{ $ev{$m} } < 2;
        push @first_ev, $item if @first_ev < 2 && !grep { $_->{term} eq $m } @first_ev;
    }
    return { total => $total, tally => \%tally, ev => \%ev, first_ev => \@first_ev };
}

sub excerpt {
    my ($text, $start, $end) = @_;
    my $from = $start - 10;
    my $lead = '…';
    if ($from <= 0) { $from = 0; $lead = ''; }
    my $snip = substr($text, $from, ($end - $start) + 20);
    $snip =~ s/\s+/ /g;
    $snip =~ s/\|/／/g;                          # 表格与列表里不能出现裸竖线
    return "$lead$snip…";
}

sub top_terms {
    my ($tally) = @_;
    my @sorted = sort { $tally->{$b} <=> $tally->{$a} || $a cmp $b } keys %$tally;
    my @parts;
    for my $t (@sorted) {
        last if @parts >= 3;
        push @parts, "「$t」×$tally->{$t}";
    }
    push @parts, '…' if @sorted > 3;
    return join('、', @parts);
}
sub scope_label {
    my ($scope) = @_;
    return '首段' if $scope eq 'head';
    return '末两段' if $scope eq 'tail';
    return '每章';
}

sub mk_shape {
    my ($label, $value, $base, $note) = @_;
    return { label => $label, hit => $note, value => $value, base => $base, evidence => [] };
}

sub findings_table {
    my ($rows, $empty) = @_;
    return "_${empty}_\n" unless @$rows;
    my @lines = ('| 组 | 命中/说明 | 观察值 | 基线 |', '|---|---|---|---|');
    for my $f (@$rows) {
        push @lines, sprintf('| %s | %s | %s | %s |',
            $f->{label}, (defined $f->{hit} && $f->{hit} ne '' ? $f->{hit} : '—'),
            $f->{value}, $f->{base});
    }
    push @lines, '';
    if (grep { $_->{evidence} && @{ $_->{evidence} } } @$rows) {
        push @lines, '证据：';
        push @lines, '';
        for my $f (@$rows) {
            next unless $f->{evidence} && @{ $f->{evidence} };
            push @lines, sprintf('- %s / %s：%s', $f->{label}, $_->{term}, $_->{snip})
                for @{ $f->{evidence} };
        }
        push @lines, '';
    }
    return join("\n", @lines);
}

sub stats {
    my @v = @_;
    return (0, 0, 0, 0, 0) unless @v;
    my $sum = 0;
    $sum += $_ for @v;
    my $mean = $sum / @v;
    my $var = 0;
    $var += ($_ - $mean) ** 2 for @v;
    $var /= @v;
    my @sorted = sort { $a <=> $b } @v;
    my $mid = int(@sorted / 2);
    my $median = @sorted % 2 ? $sorted[$mid] : ($sorted[$mid - 1] + $sorted[$mid]) / 2;
    my $cv = $mean > 0 ? sqrt($var) / $mean : 0;
    return ($mean, $cv, $sorted[0], $sorted[-1], $median);
}

sub cjk_count {
    my ($text) = @_;
    return 0 unless defined $text;
    my $n = 0;
    $n++ while $text =~ /[\x{3400}-\x{9FFF}\x{F900}-\x{FAFF}]/g;
    return $n;
}
