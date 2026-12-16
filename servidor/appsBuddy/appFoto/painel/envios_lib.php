<?php
// A autorização liga um envio pendente ao evento que o robô consultou.
// A chave e os registros de envio ficam na área protegida do painel.
function enviosPasta($cliente) {
    $pasta = PAINEL_DADOS . DIRECTORY_SEPARATOR . 'envios' . DIRECTORY_SEPARATOR . $cliente['id'];
    return is_dir($pasta) || @mkdir($pasta, 0755, true) || is_dir($pasta) ? $pasta : null;
}

function enviosChave($pasta) {
    $arquivo = $pasta . DIRECTORY_SEPARATOR . 'chave.php';
    $dados = painelLerArquivo($arquivo);
    if (isset($dados['chave'])) {
        return $dados['chave'];
    }
    $trava = @fopen($pasta . DIRECTORY_SEPARATOR . 'chave.lock', 'c');
    if (!$trava || !flock($trava, LOCK_EX)) {
        if ($trava) {
            fclose($trava);
        }
        return null;
    }
    $dados = painelLerArquivo($arquivo);
    if (!isset($dados['chave'])) {
        $nova = array('chave' => painelAleatorio(32));
        $dados = painelGravarArquivo($arquivo, $nova) ? $nova : null;
    }
    fclose($trava);
    return isset($dados['chave']) ? $dados['chave'] : null;
}

function enviosAutorizarEvento($cliente, $evento, $codigo) {
    $pasta = enviosPasta($cliente);
    $chave = $pasta ? enviosChave($pasta) : null;
    if (!$chave) {
        return null;
    }
    return hash_hmac('sha256', json_encode(array($cliente['id'], $codigo, $evento['id'], $evento['criado_em'])), $chave);
}
