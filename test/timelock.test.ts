import { expect } from "chai";
import { ethers, network } from "hardhat";

async function moveTime(seconds: number) {
  await network.provider.send("evm_increaseTime", [seconds]);
  await network.provider.send("evm_mine");
}

describe("DAOGovernance - timelock", function () {
  async function fixture() {
    const [admin, alice, recipient] = await ethers.getSigners();
    const Governance = await ethers.getContractFactory("DAOGovernance");
    const gov = await Governance.deploy(5, 400, 1_000_000_000, 2 * 24 * 3600, ethers.parseEther("2"));
    await gov.waitForDeployment();

    await gov.connect(admin).deposit({ value: ethers.parseEther("120") });
    await gov.connect(alice).deposit({ value: ethers.parseEther("90") });

    await gov.connect(admin).propose(2, recipient.address, ethers.parseEther("1"), "ops payout");
    await moveTime(10);
    await gov.connect(admin).castVote(1, 1);
    await gov.connect(alice).castVote(1, 1);
    await moveTime(500);
    await gov.queue(1);

    return { gov, admin, recipient };
  }

  it("blocks execution before timelock and allows after delay", async function () {
    const { gov, recipient } = await fixture();
    const before = await ethers.provider.getBalance(recipient.address);

    await expect(gov.execute(1)).to.be.reverted;
    await moveTime(12 * 3600 + 10);

    await expect(gov.execute(1)).to.emit(gov, "ProposalExecuted");
    const after = await ethers.provider.getBalance(recipient.address);
    expect(after).to.be.gt(before);
  });

  it("allows guardian to cancel queued proposal", async function () {
    const { gov } = await fixture();
    await expect(gov.cancel(1)).to.emit(gov, "ProposalCanceled");
    expect(await gov.getProposalState(1)).to.equal(6);
  });

  it("marks proposal expired after grace period", async function () {
    const { gov } = await fixture();
    await moveTime(12 * 3600 + 2 * 24 * 3600 + 5);
    expect(await gov.getProposalState(1)).to.equal(7);
  });
});