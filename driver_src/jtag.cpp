#include <cstdint>
#include <cstdio>

#include "jtag.h"


uint32_t Jtag::buildCmd(bool enTdo, CmdType type, uint32_t size, bool setTdi, bool setTms)
{
    uint32_t cmd = 0;
    size = size - 1;

    cmd |= (static_cast<uint32_t>(type) << static_cast<uint32_t>(Cmd::CMDTYPE_SHIFT)) & static_cast<uint32_t>(Cmd::CMDTYPE_MASK);
    cmd |= (size << static_cast<uint32_t>(Cmd::SIZE_SHIFT))  & static_cast<uint32_t>(Cmd::SIZE_MASK);

    if (enTdo)                cmd |= static_cast<uint32_t>(Cmd::EN_TDO);
    if (setTdi)               cmd |= static_cast<uint32_t>(Cmd::SET_TDI);
    if (setTms)               cmd |= static_cast<uint32_t>(Cmd::SET_TMS);

    return cmd;
}

void Jtag::init(unsigned scaler)
{
    jtagReset();

    setScaler(scaler);
    jtagEnable(true);
}

void Jtag::setScaler(uint32_t scaler) 
{
    uint32_t value = readReg(Regs::kCtrl);
    value &= ~CtrlReg::ScalerMask;
    value |= (((scaler - 1) << CtrlReg::ScalerShift) & CtrlReg::ScalerMask);
    writeReg(Regs::kCtrl, value);
}

void Jtag::jtagEnable(bool en) 
{
    uint32_t value = readReg(Regs::kCtrl);
    if (en)
        value |= CtrlReg::JtagEnable;
    else
        value &= ~CtrlReg::JtagEnable;
    writeReg(Regs::kCtrl, value);
}

void Jtag::jtagReset() 
{
    uint32_t value = readReg(Regs::kCtrl);
    value |= CtrlReg::JtagReset;
    writeReg(Regs::kCtrl, value);

    while (readReg(Regs::kCtrl) & CtrlReg::JtagReset) {
        // wait for reset
    }
}

void Jtag::putTms(uint32_t size, std::span<uint32_t> data) 
{
    transfer(CmdType::TMS, size, data, false);
}

std::span<uint32_t> Jtag::putTmsGetTdo(uint32_t size, std::span<uint32_t> data)
{
    return transfer(CmdType::TMS, size, data, true);
}

void Jtag::putTdi(uint32_t size, std::span<uint32_t> data) 
{ 
    transfer(CmdType::TDI, size, data, false);
}

std::span<uint32_t> Jtag::putTdiGetTdo(uint32_t size, std::span<uint32_t> data)
{
    return transfer(CmdType::TDI, size, data, true);
}

void Jtag::putTdiTms(uint32_t size, std::span<uint32_t> data) 
{
    transfer(CmdType::TMS_TDI, size, data, false);
}

std::span<uint32_t> Jtag::putTdiTmsGetTdo(uint32_t size, std::span<uint32_t> data)
{
    return transfer(CmdType::TMS_TDI, size, data, true);
}

void Jtag::clockTck(uint32_t size, bool tdi, bool tms) 
{
    while (!isCmdReady());
    
    uint32_t cmd = buildCmd(false, CmdType::CLOCK, size, tdi, tms);
    writeReg(Regs::kCmd, cmd);
}

std::span<uint32_t> Jtag::transfer(CmdType type, uint32_t size, std::span<uint32_t> data, bool read_tdo)
{
    for (const auto& d : data){
        while (!isTxReady());
        writeReg(Regs::kData, d);
    }
    
    uint32_t cmd = buildCmd(read_tdo, type, size, false, false);
    while (!isCmdReady());
    writeReg(Regs::kCmd, cmd);

    if(read_tdo){
        unsigned tdo_words_cnt = (size + 31) / 32;
        for (unsigned i = 0; i < tdo_words_cnt; i++){
            while (!isTdoValid());
            tdo[i] = readReg(Regs::kData);
        }

        return std::span<uint32_t>(tdo.data(), tdo_words_cnt);
    }

    return {};
}